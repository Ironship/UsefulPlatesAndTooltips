-- UsefulPlatesAndTooltips: русские тексты интеграции с IceHUD.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...

BIT.RegisterLocale("ruRU", {
  ["Shows DoesItDiePlus DoT damage, pending cast damage, kill icons and healing predictions on IceHUD's health bars."] =
    "Показывает урон от DoT, урон накладываемых заклинаний, значки добивания и прогноз исцеления от DoesItDiePlus на полосах здоровья IceHUD.",
  ["Overlays on IceHUD's vertical health bars (uses DoTInfo, HealPrediction and CastPrediction as sources)."] =
    "Наложения на вертикальных полосах здоровья IceHUD (источники: DoTInfo, HealPrediction и CastPrediction).",
  ["Draws predictions on IceHUD's vertical health bars, masked to each bar. Uses DoTInfo, HealPrediction and CastPrediction as data sources, so a source module that is switched off stops feeding its overlay here. Overlays on Blizzard's unit frames keep each module's own settings."] =
    "Рисует прогнозы на вертикальных полосах здоровья IceHUD с обрезкой по каждой полосе. Использует DoTInfo, HealPrediction и CastPrediction как источники данных: отключённый исходный модуль перестаёт давать свои значения и сюда. Наложения на фреймы Blizzard сохраняют настройки каждого модуля.",
  ["IceHUD preview for 10 seconds (sample overlays)."] =
    "Предпросмотр IceHUD на 10 секунд (пример наложений).",
  ["IceHUD is not running right now."] = "IceHUD сейчас не запущен.",

  ["Bars"] = "Полосы",
  ["Colors & skull"] = "Цвета и череп",
  ["Skull offsets"] = "Позиция черепа",
  ["Status"] = "Состояние",

  ["PLAYER BAR"] = "ПОЛОСА ИГРОКА",
  ["TARGET BAR"] = "ПОЛОСА ЦЕЛИ",
  ["FOCUS BAR"] = "ПОЛОСА ФОКУСА",
  ["TARGET OF TARGET (EXPERIMENTAL)"] = "ЦЕЛЬ ЦЕЛИ (ЭКСПЕРИМЕНТАЛЬНО)",
  ["SEGMENT COLORS"] = "ЦВЕТА СЕГМЕНТОВ",
  ["KILL ICON"] = "ЗНАЧОК ДОБИВАНИЯ",
  ["SKULL POSITION"] = "ПОЗИЦИЯ ЧЕРЕПА",
  ["Bar"] = "Полоса",
  ["Choose which IceHUD vertical bar this sample represents."] = "Выберите вертикальную полосу IceHUD для предпросмотра.",
  ["Player"] = "Игрок",
  ["Target"] = "Цель",
  ["Focus"] = "Фокус",
  ["Target of target"] = "Цель цели",
  ["Health"] = "Здоровье",
  ["DoT"] = "DoT",
  ["Cast"] = "Заклинание",
  ["Heal / HoT"] = "Исцеление / HoT",
  ["Heal"] = "Исцеление",
  ["HoT"] = "HoT",
  ["Skull"] = "Череп",
  ["Hidden (disabled for this bar)"] = "Скрыто (отключено для полосы)",
  ["No active overlays"] = "Нет активных наложений",
  ["DoT + cast building"] = "DoT + заклинание растут",
  ["Lethal damage (skull)"] = "Смертельный урон (череп)",
  ["Incoming heal + HoT"] = "Входящее исцеление + HoT",
  ["Plays a short IceHUD bar sequence: DoT and cast damage grow down until the skull triggers, then heals rise above health."] =
    "Короткая сцена для полосы IceHUD: урон DoT и заклинания растёт вниз до появления черепа, затем исцеление поднимается выше здоровья.",
  ["Sample vertical IceHUD bar using your current colors, skull size and offsets."] =
    "Пример вертикальной полосы IceHUD с вашими текущими цветами, размером черепа и смещениями.",

  ["On the player bar, IceHUD can already draw direct incoming heals itself, so Incoming heals starts off there and HoT prediction starts on."] =
    "На полосе игрока IceHUD может сам рисовать прямое входящее исцеление, поэтому «Входящее исцеление» там выключено по умолчанию, а прогноз HoT включён.",
  ["DoT damage is not offered here because DoT tracking only follows target, focus and nameplates. This bar refreshes on a light timer."] =
    "Урон DoT здесь не предлагается, так как отслеживание DoT ведётся только для цели, фокуса и табличек. Эта полоса обновляется лёгким таймером.",

  ["Show on IceHUD player bar"] = "Показывать на полосе игрока IceHUD",
  ["Draws overlays on IceHUD's PlayerHealth bar."] = "Рисует наложения на полосе PlayerHealth в IceHUD.",
  ["Player: HoT prediction"] = "Игрок: прогноз HoT",
  ["Your heals over time still to come (plus food) above the health fill."] =
    "Оставшееся ваше исцеление периодического действия (и еда) выше текущего заполнения здоровья.",
  ["Player: incoming heals"] = "Игрок: входящее исцеление",
  ["Direct incoming heals above the health fill (IceHUD can draw these natively too)."] =
    "Прямое входящее исцеление выше текущего заполнения здоровья (IceHUD тоже умеет показывать его сам).",

  ["Show on IceHUD target bar"] = "Показывать на полосе цели IceHUD",
  ["Draws overlays on IceHUD's TargetHealth bar."] = "Рисует наложения на полосе TargetHealth в IceHUD.",
  ["Target: HoT prediction"] = "Цель: прогноз HoT",
  ["Your heals over time on the target."] = "Ваше исцеление периодического действия на цели.",
  ["Target: incoming heals"] = "Цель: входящее исцеление",
  ["Direct incoming heals above the health fill."] = "Прямое входящее исцеление выше текущего заполнения здоровья.",
  ["Target: DoT damage"] = "Цель: урон DoT",
  ["Damage your tracked DoTs still have to deal, drawn over the health bar (counted downwards from the current health edge)."] =
    "Урон, который нанесут ваши отслеживаемые DoT, рисуется поверх полосы здоровья (вниз от текущего края здоровья).",
  ["Target: cast damage"] = "Цель: урон заклинания",
  ["Damage of the spell you are casting or channeling at the target, drawn after the DoT damage."] =
    "Урон заклинания, которое вы читаете или поддерживаете по цели, рисуется после урона DoT.",
  ["Target: kill icon"] = "Цель: значок добивания",
  ["Shows a skull when the counted DoT and cast damage would kill the target."] =
    "Показывает череп, когда учтённый урон DoT и заклинания убьёт цель.",

  ["Show on IceHUD focus bar"] = "Показывать на полосе фокуса IceHUD",
  ["Draws overlays on IceHUD's FocusHealth bar."] = "Рисует наложения на полосе FocusHealth в IceHUD.",
  ["Focus: HoT prediction"] = "Фокус: прогноз HoT",
  ["Your heals over time on the focus."] = "Ваше исцеление периодического действия на фокусе.",
  ["Focus: incoming heals"] = "Фокус: входящее исцеление",
  ["Direct incoming heals on the focus."] = "Прямое входящее исцеление на фокусе.",
  ["Focus: DoT damage"] = "Фокус: урон DoT",
  ["Damage your tracked DoTs still have to deal to your focus."] =
    "Урон, который ваши отслеживаемые DoT нанесут вашему фокусу.",
  ["Focus: cast damage"] = "Фокус: урон заклинания",
  ["Damage of your cast aimed at the focus."] = "Урон вашего заклинания, направленного в фокус.",
  ["Focus: kill icon"] = "Фокус: значок добивания",
  ["Kill icon for the focus."] = "Значок добивания для фокуса.",

  ["Show on IceHUD target-of-target bar"] = "Показывать на полосе «цель цели» IceHUD",
  ["Off by default; draws on IceHUD's TargetTargetHealth bar."] =
    "По умолчанию выключено; рисует на полосе TargetTargetHealth в IceHUD.",
  ["Target of target: HoT prediction"] = "Цель цели: прогноз HoT",
  ["Your heals over time on target of target."] = "Ваше исцеление периодического действия на цели цели.",
  ["Target of target: incoming heals"] = "Цель цели: входящее исцеление",
  ["Incoming heals on target of target."] = "Входящее исцеление на цель цели.",
  ["Target of target: cast damage"] = "Цель цели: урон заклинания",
  ["Damage of a cast aimed at target of target."] = "Урон заклинания, направленного в цель цели.",
  ["Target of target: kill icon"] = "Цель цели: значок добивания",
  ["Kill icon on target of target."] = "Значок добивания на цели цели.",

  ["Segments use IceHUD's own bar texture, tinted with these colors and opacities."] =
    "Сегменты используют собственную текстуру полосы IceHUD и окрашиваются этими цветами и с непрозрачностью.",
  ["Incoming heals color"] = "Цвет входящего исцеления",
  ["Color of the direct incoming-heal segment."] = "Цвет сегмента прямого входящего исцеления.",
  ["Incoming heals opacity"] = "Непрозрачность входящего исцеления",
  ["How opaque the incoming-heal segment is."] = "Насколько непрозрачным рисуется сегмент входящего исцеления.",
  ["HoT color"] = "Цвет HoT",
  ["Color of the heal-over-time segment."] = "Цвет сегмента исцеления периодического действия.",
  ["HoT opacity"] = "Непрозрачность HoT",
  ["How opaque the heal-over-time segment is."] = "Непрозрачность сегмента исцеления периодического действия.",
  ["DoT color"] = "Цвет DoT",
  ["Color of the remaining DoT damage segment."] = "Цвет сегмента оставшегося урона DoT.",
  ["DoT opacity"] = "Непрозрачность DoT",
  ["How opaque the remaining DoT damage segment is."] = "Непрозрачность сегмента оставшегося урона DoT.",
  ["Cast color"] = "Цвет заклинания",
  ["Color of the pending cast damage segment."] = "Цвет сегмента урона читаемого заклинания.",
  ["Cast opacity"] = "Непрозрачность заклинания",
  ["How opaque the pending cast damage segment is."] = "Непрозрачность сегмента урона читаемого заклинания.",
  ["Skull size"] = "Размер черепа",
  ["Size of the kill icon in pixels (default 22)."] = "Размер значка добивания в пикселях (по умолчанию 22).",
  ["Count DoT damage for the kill icon"] = "Учитывать урон DoT для значка добивания",
  ["The kill icon appears when DoT damage (and optionally cast damage) reaches current health."] =
    "Значок добивания появляется, когда урон DoT (и при необходимости урона заклинания) достигает текущего здоровья.",
  ["Count cast damage for the kill icon"] = "Учитывать урон заклинания для значка добивания",
  ["Include pending cast damage in the kill-icon check."] =
    "Включать урон читаемого заклинания в проверку значка добивания.",
  ["Test overlays"] = "Проверить наложения",
  ["Preview for 10 s"] = "Предпросмотр на 10 с",
  ["Shows sample overlays on IceHUD bars that have a unit for 10 seconds. Does not save anything."] =
    "Показывает пример наложений на полосах IceHUD с существующей единицей в течение 10 секунд. Ничего не сохраняет.",

  ["Offsets of the kill icon from the top center of each bar, in pixels. Negative Y moves it down over the bar."] =
    "Смещение значка добивания от верхнего центра каждой полосы в пикселях. Отрицательное Y сдвигает его вниз на полосу.",
  ["Target X offset"] = "Цель: смещение X",
  ["Horizontal offset of the kill icon."] = "Горизонтальное смещение значка добивания.",
  ["Target Y offset"] = "Цель: смещение Y",
  ["Vertical offset of the kill icon."] = "Вертикальное смещение значка добивания.",
  ["Focus X offset"] = "Фокус: смещение X",
  ["Focus Y offset"] = "Фокус: смещение Y",
  ["Target of target X offset"] = "Цель цели: смещение X",
  ["Target of target Y offset"] = "Цель цели: смещение Y",

  ["Supported IceHUD bar settings: normal (not rotated) vertical bars with standard bottom-to-top fill. Bars with Rotate bar, inverse/expand/reverse fill or masked fill are skipped on purpose so predictions never draw on the wrong edge."] =
    "Поддерживаемые настройки полос IceHUD: обычные (не повёрнутые) вертикальные полосы с заполнением снизу вверх. Полосы с поворотом, инверсным/расширяющимся/обратным или маскированным заполнением намеренно пропускаются, чтобы прогнозы никогда не рисовались у неверного края.",
  ["If the separate addon IceHUD_DIDP_Bridge is enabled, this built-in integration stands down automatically so two overlays never draw on the same bar."] =
    "Если включён отдельный аддон IceHUD_DIDP_Bridge, эта встроенная интеграция автоматически отключается, чтобы два наложения не рисовались на одной полосе.",
  ["Commands: /upt icehud opens this page, /upt icehud test shows sample overlays for 10 seconds, /upt icehud status prints the bar states in chat."] =
    "Команды: /upt icehud открывает эту страницу, /upt icehud test показывает пример наложений на 10 секунд, /upt icehud status выводит состояние полос в чат.",
  ["Applies Minimal, Classic or Juicy segment opacities and skull size."] = "Применяет непрозрачность отрезков и размер черепа минималистичного, классического или яркого вида.",
  ["Shows the detected IceHUD bar modules and their current overlay status."] = "Показывает найденные полосы IceHUD и состояние их наложений.",
})
