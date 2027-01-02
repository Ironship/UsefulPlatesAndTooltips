-- UsefulPlatesAndTooltips: русские тексты окна настроек и основных модулей.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, см. LICENSE.
--
-- Ключи — английские строки из кода; сохраняйте все %s и %d в том же порядке.
-- Общие строки находятся здесь, тексты отдельных модулей — в их собственных файлах.

local _, BIT = ...

BIT.RegisterLocale("ruRU", {
  -- вкладки
  ["Spells"] = "Заклинания",
  ["SpellDamageInfo"] = "SpellDamageInfo",
  ["The damage and healing from each spell's description on your action buttons and in its tooltip."] =
    "Урон и исцеление из описания каждого заклинания на кнопках действий и в подсказке.",
  ["Cast"] = "Применение",
  ["Cast prediction"] = "Прогноз заклинаний",
  ["The damage the spell you are casting should deal, drawn on enabled unit frames and the target's nameplate. Channels show estimated damage remaining until the channel ends. Crits, procs and resists cannot be predicted."] =
    "Предполагаемый урон применяемого заклинания на выбранных рамках и табличке цели. Для поддерживаемых заклинаний показывается оставшийся урон до конца применения. Критические удары, срабатывания эффектов и сопротивление предсказать нельзя.",
  ["DoTs"] = "Периодический урон",
  ["DoTInfo"] = "DoTInfo",
  ["Marks on the target's health bar the damage your DoTs still have to deal, with a kill icon when they will finish it."] =
    "Показывает на полосе здоровья цели оставшийся урон от ваших эффектов периодического урона и значок убийства, если они добьют цель.",
  ["Stats"] = "Характеристики",
  ["StatsInfo"] = "StatsInfo",
  ["In an item's tooltip: what its stats change against the item you wear in that slot."] =
    "В подсказке предмета показывает, как его характеристики изменятся по сравнению с надетым предметом в том же слоте.",
  ["Points"] = "Очки",
  ["ResourceDing"] = "ResourceDing",
  ["A sound when your combo points are full, and the points as dots under the target; for casters a sound when mana climbs to a level, and for warlocks one on each Soul Shard."] =
    "Звук при заполнении серии приёмов и точки под целью; для заклинателей — звук при достижении заданного уровня маны, для чернокнижников — звук при получении каждого осколка души.",
  ["Range"] = "Дальность",
  ["A red X over your target while it is out of range, a green checkmark while it is in range."] =
    "Красный крест над целью вне досягаемости и зелёная галочка, когда цель в пределах досягаемости.",
  ["Shields"] = "Щиты",
  ["The remaining absorb of a shield on your frames and nameplates."] =
    "Остаток поглощения щита на рамках и табличках.",
  ["Heals"] = "Исцеление",
  ["Heal prediction"] = "Прогноз исцеления",
  ["Incoming healing on player, target, focus, target-of-target, party, raid frames and nameplates (native direct heals and estimates for your own HoTs)."] =
    "Входящее исцеление на рамках игрока, цели, фокуса, цели цели, группы, рейда и на табличках (системное прямое исцеление и оценка ваших эффектов исцеления со временем).",
  ["Hunter"] = "Охотник",
  ["Hunter range"] = "Дальность охотника",
  ["Six native dots tell a hunter the approximate range, 8-10 yd to 30-35 yd; a seventh past 35 yd with Hawk Eye."] =
    "Шесть системных точек показывают охотнику примерную дальность от 8–10 до 30–35 м; с «Орлиным глазом» добавляется седьмая точка дальше 35 м.",
  ["Hunter only. Settings are here for an alt."] = "Только для охотников. Настройки доступны и для другого персонажа.",

  -- окно настроек
  ["Settings"] = "Настройки",
  ["Enable %s"] = "Включить %s",
  ["Reload UI"] = "Перезагрузить интерфейс",
  ["Reset module"] = "Сбросить модуль",
  ["Reset all settings for %s? The interface will reload. Module enable state, learned data and shared settings are kept."] =
    "Сбросить все настройки модуля %s? Интерфейс будет перезагружен. Состояние модуля, накопленные данные и общие настройки сохранятся.",
  ["Cannot reset %s: defaults are unavailable."] = "Не удалось сбросить %s: настройки по умолчанию недоступны.",
  ["Cannot reset settings: reloading the interface is unavailable."] = "Не удалось сбросить настройки: перезагрузка интерфейса недоступна.",
  ["Cannot reset %s: its settings are invalid."] = "Не удалось сбросить %s: настройки повреждены.",
  ["Cannot reset %s appearance: %s"] = "Не удалось сбросить оформление %s: %s",
  ["Running."] = "Работает.",
  ["Open settings"] = "Открыть настройки",
  ["Open the settings window. You can also type /upt."] = "Открывает окно настроек. Также можно ввести /upt.",
  ["The settings have their own window. You can also type /upt."] =
    "Настройки открываются в отдельном окне. Также можно ввести /upt.",
  ["Switched on after a reload of the interface."] = "Включится после перезагрузки интерфейса.",
  ["Switched off after a reload of the interface."] = "Выключится после перезагрузки интерфейса.",
  ["Its settings are here while it runs; its appearance and a sample preview are below -- they need no module runtime. Tick Enable to open the settings before the next reload."] =
    "Настройки доступны здесь, пока модуль работает; его оформление и пример ниже доступны и без запущенного модуля. Отметьте «Включить», чтобы открыть настройки до следующей перезагрузки.",
  ["This module is switched off. Tick Enable above to open its settings and live preview before the next reload."] =
    "Этот модуль выключен. Отметьте «Включить» выше, чтобы открыть его настройки и предпросмотр до следующей перезагрузки.",
  ["%s is switched off. /upt opens the settings, where it can be switched on."] =
    "%s выключен. Введите /upt, чтобы открыть настройки и включить его.",
  ["%s/%s: tabs"] = "%s/%s: вкладки",
  ["%s/%s: select  ·  %s/%s: move / adjust  ·  %s: activate  ·  %s: back"] =
    "%s/%s: выбрать  ·  %s/%s: переместить / настроить  ·  %s: применить  ·  %s: назад",
  ["ConsolePort: D-pad: select · use the cursor's button hints"] =
    "ConsolePort: крестовина: выбор · следуйте подсказкам кнопок курсора",
  ["/upt opens the settings; /upt <part> opens a part's tab (%s)%s; /upt lang sets the language."] =
    "/upt открывает настройки; /upt <part> открывает вкладку модуля (%s)%s; /upt lang меняет язык.",
  ["; /upt probe records what StatsInfo can read"] =
    "; /upt probe записывает, что может прочесть StatsInfo",

  -- команда смены языка
  ["%d texts shown so far have no translation in this language."] =
    "Пока без перевода на этот язык показано строк: %d.",
  ["Unknown language %s. Use auto, en or one of: %s."] =
    "Неизвестный язык %s. Используйте auto, en или один из вариантов: %s.",
  ["Auto (game language)"] = "Авто (язык игры)",
  ["The language of the settings, tooltips and chat lines of this addon. It changes after a reload. Auto follows the game's language."] =
    "Язык настроек, подсказок и строк чата этого аддона. Меняется после перезагрузки. «Авто» следует языку игры.",
  ["The language changes after /reload."] = "Язык изменится после команды /reload.",
  ["Language: %s. /upt lang auto, /upt lang en, /upt lang <code> (%s) or /upt lang missing."] =
    "Язык: %s. /upt lang auto, /upt lang en, /upt lang <code> (%s) или /upt lang missing.",

  -- выбор рамки
  ["the health bar"] = "полоса здоровья",
  ["where the kill icon should go"] = "место для значка убийства",
  ["(this frame has no name to save)"] = "(у этой рамки нет имени для сохранения)",
  ["nothing under the mouse"] = "под курсором ничего нет",
  ["DoesItDiePlus: click %s (right-click to cancel)"] = "DoesItDiePlus: щёлкните %s (правый щелчок — отмена)",
  ["Frame pick stopped after an error: %s. You can still type a frame name."] =
    "Выбор рамки остановлен из-за ошибки: %s. Имя рамки можно ввести вручную.",
  ["Frame pick cancelled."] = "Выбор рамки отменён.",
  ["Nothing to pick there."] = "Здесь нечего выбрать.",
  ["That frame has no name to save, so it cannot be found again after a reload. Try the frame around it, or type a path."] =
    "У этой рамки нет имени для сохранения, поэтому после перезагрузки её не найти. Выберите внешнюю рамку или введите путь.",
  ["automatic"] = "автоматически",
  ["%s not found"] = "%s не найдена",
  ["/upt frame target|icon|focus|player|plate <path> sets one (\"clear\" removes it); /upt pick target|icon|focus|player"] =
    "/upt frame target|icon|focus|player|plate <path> задаёт рамку (\"clear\" удаляет её); /upt pick target|icon|focus|player",
  ["/upt pick target|icon|focus|player, then click the frame on screen (right-click cancels)."] =
    "/upt pick target|icon|focus|player, затем щёлкните нужную рамку на экране (правый щелчок отменяет выбор).",
  ["Click the spot for the kill icon. Right-click cancels."] =
    "Щёлкните место для значка убийства. Правый щелчок отменяет выбор.",
  ["Click the health bar of %s. Right-click cancels."] =
    "Щёлкните полосу здоровья %s. Правый щелчок отменяет выбор.",
  ["Picked %s for %s."] = "Для %s выбрана рамка %s.",

  -- дорожки на табличках
  ["Hunter rail overlaps combo dots."] = "Шкала охотника перекрывает точки серии приёмов.",
  ["Hunter rail overlaps shard diamonds."] = "Шкала охотника перекрывает ромбы осколков.",
  ["Combo dots overlap shard diamonds."] = "Точки серии приёмов перекрывают ромбы осколков.",
  ["Range icon overlaps hunter rail."] = "Значок дистанции перекрывает шкалу охотника.",
  ["Range icon overlaps combo dots."] = "Значок дистанции перекрывает точки серии приёмов.",
  ["Range icon overlaps shard diamonds."] = "Значок дистанции перекрывает ромбы осколков.",
  ["Execute icon overlaps hunter rail."] = "Значок казни перекрывает шкалу охотника.",
  ["Execute icon overlaps combo dots."] = "Значок казни перекрывает точки серии приёмов.",
  ["Execute icon overlaps shard diamonds."] = "Значок казни перекрывает ромбы осколков.",
  ["DoT icon overlaps hunter rail."] = "Значок периодического урона перекрывает шкалу охотника.",
  ["DoT icon overlaps combo dots."] = "Значок периодического урона перекрывает точки серии приёмов.",
  ["DoT icon overlaps shard diamonds."] = "Значок периодического урона перекрывает ромбы осколков.",
  ["Range icon overlaps execute icon."] = "Значок дистанции перекрывает значок казни.",
  ["Range icon overlaps DoT icon."] = "Значок дистанции перекрывает значок периодического урона.",
  ["Execute icon overlaps DoT icon."] = "Значок казни перекрывает значок периодического урона.",
  ["Nameplate lanes are clear."] = "Дорожки на табличках не перекрываются.",

  -- общие настройки и предпросмотр
  ["Live preview"] = "Предпросмотр",
  ["Nameplate lanes"] = "Дорожки таблички",
  ["Bar"] = "Полоса",
  ["Display"] = "Отображение",
  ["Position"] = "Положение",
  ["Preview"] = "Предпросмотр",
  ["Player"] = "Игрок",
  ["Target"] = "Цель",
  ["Party"] = "Группа",
  ["Print"] = "Вывести",
  ["Height"] = "Высота",
  ["Health"] = "Здоровье",
  ["Frost"] = "Лёд",
  ["Marker"] = "Маркер",
  ["Text"] = "Текст",
  ["Nameplates"] = "Таблички",
  ["Reset"] = "Сбросить",
  ["Combo"] = "Серия приёмов",
  ["Combo points"] = "Очки серии приёмов",
  ["Effects"] = "Эффекты",
  ["Spell"] = "Заклинание",
  ["TRY IT"] = "ПОПРОБУЙТЕ",
  ["Target health"] = "Здоровье цели",
  ["FRAMES"] = "РАМКИ",
  ["Show on target frame"] = "Показывать на рамке цели",
  ["Show on focus frame"] = "Показывать на рамке фокуса",
  ["Show on nameplates"] = "Показывать на табличках",
  ["Target beats mouseover"] = "Цель важнее наведения курсора",
  ["Fill color"] = "Цвет заливки",
  ["Fill opacity"] = "Непрозрачность заливки",
  ["Fill style"] = "Стиль заливки",
  ["Outline"] = "Контур",
  ["Outline color"] = "Цвет контура",
  ["Outline opacity"] = "Непрозрачность контура",
  ["Text position"] = "Положение текста",
  ["Centered on the bar"] = "По центру полосы",
  ["Left of the bar"] = "Слева от полосы",
  ["Inside the bar, right end"] = "Внутри полосы, у правого края",
  ["Text size"] = "Размер текста",
  ["Text color"] = "Цвет текста",
  ["Icon size"] = "Размер значка",
  ["Icon horizontal offset"] = "Смещение значка по горизонтали",
  ["Icon vertical offset"] = "Смещение значка по вертикали",
  ["Reset this tab"] = "Сбросить эту вкладку",
  ["Look presets  v"] = "Шаблоны оформления  v",
  ["%d-%d of %d"] = "%d–%d из %d",
  ["Off"] = "Выкл.",
  ["None"] = "Нет",
  ["Solid"] = "Сплошной",
  ["Dashed"] = "Пунктирный",
  ["Raid skull"] = "Рейдовый череп",
  ["Red X"] = "Красный крест",

  -- панель оформления
  ["Appearance"] = "Оформление",
  ["APPEARANCE"] = "ОФОРМЛЕНИЕ",
  ["Advanced"] = "Дополнительно",
  ["Hide advanced"] = "Скрыть дополнительные настройки",
  ["Editing: this module"] = "Настройка: этот модуль",
  ["Editing: all modules"] = "Настройка: все модули",
  ["Palette (arbitrary RGB)"] = "Палитра (произвольный RGB)",
  ["RGB %s:"] = "RGB %s:",
  ["Font path:"] = "Путь к шрифту:",
  ["Font size"] = "Размер шрифта",
  ["Text outline"] = "Контур текста",
  ["Thick outline"] = "Толстый контур",
  ["Scale"] = "Масштаб",
  ["Opacity"] = "Непрозрачность",
  ["Size"] = "Размер",
  ["Shape"] = "Форма",
  ["Border"] = "Граница",
  ["Thickness"] = "Толщина",
  ["Gap"] = "Интервал",
  ["Length"] = "Длина",
  ["Segments"] = "Сегменты",
  ["Stripes"] = "Полосы",
  ["Reduced motion"] = "Уменьшить анимацию",
  ["Limits the animations (pulses, glides, sweeps) to the calm ones."] =
    "Ограничивает анимации (пульсацию, скольжение и пробег) более спокойными вариантами.",
  ["Minimal"] = "Минималистичный",
  ["Classic"] = "Классический",
  ["Juicy"] = "Яркий",
  ["Minimal preset"] = "Минималистичный шаблон",
  ["Reset this module's appearance"] = "Сбросить оформление этого модуля",
  ["Reset shared appearance (all modules)"] = "Сбросить общее оформление (все модули)",
  ["Reset changes only the appearance: gameplay settings, sounds, anchors and learned values stay."] =
    "Сброс затрагивает только оформление: игровые настройки, звуки, точки привязки и накопленные значения сохраняются.",
  ["Sample: fictitious data, not the live game"] = "Пример: вымышленные данные, не из игры",
  ["Sample text 123"] = "Пример текста 123",

  -- роли цветов палитры
  ["accent"] = "акцент",
  ["text"] = "текст",
  ["muted"] = "приглушённый",
  ["damage"] = "урон",
  ["heal"] = "исцеление",
  ["absorb"] = "поглощение",
  ["good"] = "хорошо",
  ["bad"] = "плохо",
  ["unknown"] = "неизвестно",
  ["resource"] = "ресурс",
  ["distanceNear"] = "дальность: близко",
  ["distanceMid"] = "дальность: средняя",
  ["distanceFar"] = "дальность: далеко",

  -- палитра цветов
  ["Custom color..."] = "Свой цвет...",
  ["Custom %s"] = "Свой цвет: %s",
  ["Purple"] = "Пурпурный",
  ["Gold"] = "Золотой",
  ["White"] = "Белый",
  ["Red"] = "Красный",
  ["Orange"] = "Оранжевый",
  ["Green"] = "Зелёный",
  ["Cyan"] = "Голубой",
  ["Pink"] = "Розовый",
  ["Black"] = "Чёрный",
  ["Crimson"] = "Алый",
  ["Maroon"] = "Бордовый",
  ["Coral"] = "Коралловый",
  ["Amber"] = "Янтарный",
  ["Yellow"] = "Жёлтый",
  ["Lime"] = "Лаймовый",
  ["Forest"] = "Лесной",
  ["Mint"] = "Мятный",
  ["Teal"] = "Бирюзовый",
  ["Sky blue"] = "Небесно-голубой",
  ["Blue"] = "Синий",
  ["Navy"] = "Тёмно-синий",
  ["Indigo"] = "Индиго",
  ["Violet"] = "Фиолетовый",
  ["Magenta"] = "Пурпурно-красный",
  ["Lavender"] = "Лавандовый",
  ["Peach"] = "Персиковый",
  ["Bone"] = "Костяной",
  ["Brown"] = "Коричневый",
  ["Olive"] = "Оливковый",
  ["Ice"] = "Ледяной",
  ["Silver"] = "Серебряный",
  ["Gray"] = "Серый",
  ["Charcoal"] = "Угольный",

  -- группы текстур
  ["Basic"] = "Основные",
  ["Blizzard"] = "Blizzard",
  ["Soft"] = "Мягкие",
  ["Bar shapes"] = "Формы полос",
  ["Patterns"] = "Узоры",
  ["Organic"] = "Природные",
  ["Material"] = "Материалы",
  ["Colorful (own colors)"] = "Цветные (собственные цвета)",
  ["Shared media"] = "Общие медиафайлы",

  -- текстуры
  ["Flat"] = "Плоская",
  ["Fade in from left"] = "Появление слева",
  ["Health bar texture"] = "Текстура полосы здоровья",
  ["Raid bar texture"] = "Текстура рейдовой полосы",
  ["Raid power texture"] = "Текстура рейдового ресурса",
  ["Skill bar texture"] = "Текстура полосы умения",
  ["Loading bar texture"] = "Текстура полосы загрузки",
  ["Glass (light top, dark bottom)"] = "Стекло (свет сверху, тёмное снизу)",
  ["Bevel (light to dark)"] = "Скос (от светлого к тёмному)",
  ["Cylinder (bright middle)"] = "Цилиндр (светлая середина)",
  ["Inset (dark to light)"] = "Вдавленная (от тёмного к светлому)",
  ["Top shine"] = "Блик сверху",
  ["Rim glow (top and bottom)"] = "Свечение по краям (сверху и снизу)",
  ["Fade out to the right"] = "Затухание вправо",
  ["Fade out to the left"] = "Затухание влево",
  ["Fade at both ends"] = "Затухание с обоих концов",
  ["Diagonal stripes"] = "Диагональные полосы",
  ["Diagonal stripes, other way"] = "Диагональные полосы в другую сторону",
  ["Wide diagonal stripes"] = "Широкие диагональные полосы",
  ["Vertical lines"] = "Вертикальные линии",
  ["Vertical lines, wide"] = "Широкие вертикальные линии",
  ["Horizontal lines"] = "Горизонтальные линии",
  ["Horizontal lines, wide"] = "Широкие горизонтальные линии",
  ["Scanlines"] = "Строки развертки",
  ["Crosshatch"] = "Перекрёстная штриховка",
  ["Grid"] = "Сетка",
  ["Checkerboard"] = "Шахматная доска",
  ["Dots"] = "Точки",
  ["Big dots"] = "Крупные точки",
  ["Diamonds"] = "Ромбы",
  ["Zigzag"] = "Зигзаг",
  ["Chevrons"] = "Шевроны",
  ["Waves"] = "Волны",
  ["Bricks"] = "Кирпичи",
  ["Carbon fibre"] = "Углеродное волокно",
  ["Noise"] = "Шум",
  ["Brushed metal"] = "Шлифованный металл",
  ["Tube (round highlight)"] = "Трубка (круглый блик)",
  ["Chrome bands"] = "Хромированные полосы",
  ["Glass, strong"] = "Стекло, яркое",
  ["Glow in the middle"] = "Свечение в центре",
  ["Dark edges"] = "Тёмные края",
  ["Two tones (light over dark)"] = "Два тона (светлый над тёмным)",
  ["Four steps"] = "Четыре ступени",
  ["Capsule (rounded ends)"] = "Капсула (скруглённые концы)",
  ["Bright leading edge"] = "Яркий передний край",
  ["Segments, 5 (20% each)"] = "Сегменты: 5 (по 20%)",
  ["Segments, 10 (10% each)"] = "Сегменты: 10 (по 10%)",
  ["Segments, 20 (5% each)"] = "Сегменты: 20 (по 5%)",
  ["Hexagons"] = "Шестиугольники",
  ["Triangles"] = "Треугольники",
  ["Argyle diamonds"] = "Ромбы аргайл",
  ["Plaid"] = "Шотландская клетка",
  ["Houndstooth"] = "Гусиная лапка",
  ["Sparkles"] = "Искры",
  ["Crosses"] = "Кресты",
  ["Rings"] = "Кольца",
  ["Clouds"] = "Облака",
  ["Marble"] = "Мрамор",
  ["Wood grain"] = "Древесная текстура",
  ["Camouflage"] = "Камуфляж",
  ["Leopard spots"] = "Пятна леопарда",
  ["Cracked earth"] = "Потрескавшаяся земля",
  ["Glowing veins"] = "Светящиеся прожилки",
  ["Bubbles"] = "Пузыри",
  ["Fish scales"] = "Рыбья чешуя",
  ["Water ripples"] = "Рябь на воде",
  ["Sand"] = "Песок",
  ["Zebra"] = "Зебра",
  ["Leather"] = "Кожа",
  ["Woven cloth"] = "Тканое полотно",
  ["Basket weave"] = "Плетёная корзина",
  ["Scratched metal"] = "Поцарапанный металл",
  ["Beveled tiles"] = "Скошенные плитки",
  ["Rivets"] = "Заклёпки",
  ["Louvers"] = "Жалюзи",
  ["Rainbow"] = "Радуга",
  ["Fire"] = "Огонь",
  ["Lava"] = "Лава",
  ["Blood"] = "Кровь",
  ["Sunset"] = "Закат",
  ["Plasma"] = "Плазма",
  ["Aurora"] = "Северное сияние",
  ["Ocean (light to deep)"] = "Океан (от светлого к тёмному)",
  ["Flame (top to bottom)"] = "Пламя (сверху вниз)",
  ["Toxic"] = "Ядовитый",
  ["Steel blue"] = "Стальной синий",
})

-- The settings reorganisation (0.9.131-beta.5): the Frames page, the Show on blocks, shared labels and tips.
BIT.RegisterLocale("ruRU", {
  ["Only for another unit frame addon (ElvUI, Shadowed Unit Frames, ...) or custom nameplates: tell the addon where its health bars are. Empty rows are automatic. The markers of DoTs, Cast, Shields and Heals use these."] =
    "Только для другого аддона рамок (ElvUI, Shadowed Unit Frames, ...) или своих табличек: укажите аддону, где находятся их полосы здоровья. Пустые строки работают автоматически. Эти значения используют маркеры вкладок «DoT», «Применение», «Щиты» и «Лечение».",
  ["Where another unit frame addon's health bars are, for every marker the addon draws."] =
    "Где находятся полосы здоровья другого аддона рамок, для каждого маркера аддона.",
  ["The art of the fill: patterns, glass and bevel shadings, Blizzard's bar textures and every LibSharedMedia texture."] =
    "Вид заливки: узоры, стеклянные и рельефные оттенки, текстуры полос Blizzard и любая текстура LibSharedMedia.",
  ["The fill's color. A style with colors of its own ignores it."] =
    "Цвет заливки. Стиль со своими цветами его игнорирует.",
  ["How strongly the fill covers what is under it."] =
    "Насколько сильно заливка закрывает то, что под ней.",
  ["Which end of the bar the fill starts from."] =
    "С какого края полосы начинается заливка.",
  ["A hairline around the marker."] =
    "Тонкая линия вокруг маркера.",
  ["The color of the outline."] =
    "Цвет контура.",
  ["How strongly the outline shows."] =
    "Насколько заметен контур.",
  ["The width of the outline in pixels."] =
    "Толщина контура в пикселях.",
  ["The length of each dash of a dashed outline."] =
    "Длина каждого штриха пунктирного контура.",
  ["The size of the text in pixels."] =
    "Размер текста в пикселях.",
  ["The color of the text."] =
    "Цвет текста.",
  ["Where the text sits."] =
    "Где расположен текст.",
  ["How see-through everything of this part is."] =
    "Насколько прозрачно всё в этой части.",
  ["Makes everything of this part bigger or smaller."] =
    "Увеличивает или уменьшает всё в этой части.",
  ["The space between the parts, in pixels."] =
    "Расстояние между частями в пикселях.",
  ["How long the parts are, in pixels."] =
    "Длина частей в пикселях.",
  ["How thick the parts are, in pixels."] =
    "Толщина частей в пикселях.",
  ["The shape the parts are drawn in."] =
    "Форма, в которой рисуются части.",
  ["SHOW ON"] =
    "ГДЕ ПОКАЗЫВАТЬ",
  ["The target's own plate gets the same marker, with its own colors on the Nameplates tab; enemy bars are red."] =
    "Табличка цели получает такой же маркер со своими цветами на вкладке «Таблички»; полосы противников красные.",
  ["BEHAVIOR"] =
    "ПОВЕДЕНИЕ",
  ["MANA COST"] =
    "СТОИМОСТЬ МАНЫ",
  ["DoTs has its own kill icon (DoTs > Kill icon). If you use both, set both, or switch one off."] =
    "У DoT есть свой значок убийства (DoT > Значок убийства). Если вы используете оба, настройте оба или отключите один.",
  ["Cast prediction has its own kill icon (Cast > Marker). If you use both, set both, or switch one off."] =
    "У прогноза каста есть свой значок убийства (Применение > Маркер). Если вы используете оба, настройте оба или отключите один.",
  ["Keep this on to show the marker on your screen's target health bar. Plater changes nameplates, not that frame; if you use a separate unit frame addon, set its bar on the Frames page. Turn off to keep the marker on nameplates and the focus frame only. On Retail this also hides the rogue's aura icons above the target bar. The kill icon has its own switch in the Kill icon tab."] =
    "Оставьте настройку включённой, чтобы маркер отображался на полосе здоровья цели на экране. Plater изменяет таблички, а не эту рамку; если вы используете отдельный аддон рамок, укажите его полосу на странице «Рамки». Отключите настройку, чтобы маркер оставался только на табличках и рамке фокуса. В Retail это также скрывает значки аур разбойника над полосой цели. У значка убийства отдельная настройка на вкладке «Значок убийства».",
  ["Draws the same marker (and optionally the kill icon) on your focus frame's health bar for your DoTs on the focused enemy, in the nameplate look (Nameplates tab)."] =
    "Отображает такой же маркер (и, при желании, значок убийства) на полосе здоровья рамки фокуса для ваших DoT на противнике в фокусе, в оформлении табличек (вкладка «Таблички»).",
  ["Draws a marker (and optionally the kill icon) on every enemy nameplate with your DoTs on it, in its own look on the Nameplates tab."] =
    "Отображает маркер (и, при желании, значок убийства) на каждой табличке противника с вашими DoT, в собственном оформлении на вкладке «Таблички».",
  ["Show dividers between DoTs"] =
    "Показывать разделители между DoT",
  ["Glow thickness"] =
    "Толщина свечения",
  ["Another unit frame addon"] =
    "Другой аддон рамок",
  ["Open Frames"] =
    "Открыть «Рамки»",
  ["ElvUI, Shadowed Unit Frames and other unit frame addons: where their health bars are is set once for every marker, on the Frames page."] =
    "ElvUI, Shadowed Unit Frames и другие аддоны рамок: где находятся их полосы здоровья, задаётся один раз для всех маркеров на странице «Рамки».",
  ["Features"] =
    "Функции",
  ["Experiments (on by default in this beta)"] =
    "Эксперименты (в этой бете включены по умолчанию)",
  ["Aura-gated segments on nameplates (experiment)"] =
    "Сегменты по ауре на табличках (эксперимент)",
  ["Aura-gated segment on the target frame (experiment)"] =
    "Сегмент по ауре на рамке цели (эксперимент)",
  ["Diagnostics"] =
    "Диагностика",
  ["Show native next to plain segments"] =
    "Показывать нативные рядом с обычными сегментами",
  ["Show on player frame"] =
    "Показывать на рамке игрока",
  ["Show on target of target frame"] =
    "Показывать на рамке цели цели",
  ["The fill style of the band for the healing other healers have coming."] =
    "Вид заливки полосы для лечения других целителей.",
  ["The color of the band for the healing other healers have coming."] =
    "Цвет полосы для лечения других целителей.",
  ["How strongly the band for other healers' healing covers the bar."] =
    "Насколько сильно полоса лечения других целителей закрывает полосу.",
  ["The fill style of the segment for your heals over time."] =
    "Вид заливки сегмента для вашего лечения со временем.",
  ["The color of the segment for your heals over time."] =
    "Цвет сегмента для вашего лечения со временем.",
  ["How strongly the segment for your heals over time covers the bar."] =
    "Насколько сильно сегмент вашего лечения со временем закрывает полосу.",
  ["The Show on target frame option controls this sample; the other Show on options control live frames. The segment starts at the health edge (the green bar's end) and is cropped at the bar's right end when the heal would overheal."] =
    "Параметр «Показывать на рамке цели» управляет этим образцом; остальные параметры «Показывать на…» управляют реальными рамками. Сегмент начинается от края здоровья (конец зелёной полосы) и обрезается у правого края полосы, если лечение будет избыточным.",
  ["How high the rail sits above the plate's health bar. Positive is up, negative is under the bar. The same seat as the combo dots."] =
    "Как высоко планка находится над полосой здоровья таблички. Положительное значение — вверх, отрицательное — под полосой. То же место, что у очков серии.",
  ["Mark size"] =
    "Размер метки",
  ["Dot size (saved)"] =
    "Размер точек (сохраняется)",
  ["Size of the combo points and soul shards. This changes the saved setting, the same one as on the Combo tab."] =
    "Размер очков серии и осколков души. Это меняет сохранённую настройку, ту же, что на вкладке «Серия».",
  ["Height (saved)"] =
    "Высота (сохраняется)",
  ["Height of the resource in the selected tab. Positive is up, negative is under the bar. This changes the saved setting, the same one as on the Combo / Shards tab."] =
    "Высота ресурса на выбранной вкладке. Положительное значение — вверх, отрицательное — под полосой. Это меняет сохранённую настройку, ту же, что на вкладке «Серия приёмов» / «Осколки».",
  ["Dot height above the bar"] =
    "Высота точек над полосой",
  ["How high the dots sit above the health bar. Positive is up, negative is under the bar. The same seat as the hunter rail."] =
    "Как высоко точки находятся над полосой здоровья. Положительное значение — вверх, отрицательное — под полосой. То же место, что у планки охотника.",
  ["Shard height above the bar"] =
    "Высота осколков над полосой",
  ["How high the diamonds sit above the health bar. Positive is up, negative is under the bar; they move independently of the dots."] =
    "Как высоко ромбы находятся над полосой здоровья. Положительное значение — вверх, отрицательное — под полосой; они двигаются независимо от точек.",
  ["Show on"] =
    "Показывать на",
})

-- Simulate (0.9.131-beta.6): the shared Simulate block, its scenes and names.
BIT.RegisterLocale("ruRU", {
  ["SIMULATE"] =
    "СИМУЛЯЦИЯ",
  ["Simulate"] =
    "Симуляция",
  ["Settings you change while it plays show at once."] =
    "Настройки, которые вы меняете во время воспроизведения, действуют сразу.",
  ["A cast lands and the health drops; the next one is lethal and shows the kill icon."] =
    "Заклинание попадает, здоровье падает; следующее смертельно и показывает значок убийства.",
  ["A heal is cast and lands, then its heal over time ticks down."] =
    "Лечение применяется и достигает цели, затем его лечение со временем убывает.",
  ["The target runs in through every band, from 35+ yd to melee and the dead zone."] =
    "Цель подбегает через все полосы, от 35+ ярдов до ближнего боя и мёртвой зоны.",
  ["Try: out of range"] =
    "Проверка: вне зоны действия",
  ["Try: no nameplate"] =
    "Проверка: нет таблички",
  ["The target steps in and out of range, then loses its nameplate."] =
    "Цель входит в зону действия и выходит из неё, затем теряет табличку.",
  ["The points come in one by one, then the finisher spends them."] =
    "Очки накапливаются по одному, затем завершающий приём их тратит.",
  ["Three hits land: the shield takes them first, then the health, and the shield breaks."] =
    "Приходят три удара: сначала их принимает щит, потом здоровье, и щит ломается.",
  ["Reset frames"] = "Сбросить рамки",
  ["Frames reset: %d paths cleared, the addon finds the frames by itself again."] =
    "Рамки сброшены: очищено путей: %d, аддон снова находит рамки сам.",
  ["Frames: no path was set, the addon already finds the frames by itself."] =
    "Рамки: ни один путь не был задан, аддон уже находит рамки сам.",

  -- Профили
  ["Profiles"] = "Профили",
  ["Profile: %s"] = "Профиль: %s",
  ["Default"] = "По умолчанию",
  ["Default (shared)"] = "По умолчанию (общий)",
  ["Separate settings and enabled modules per character, or shared across characters."] =
    "Отдельные настройки и включённые модули для каждого персонажа или общие для всех.",
  ["Profiles save which modules are enabled and all module settings (appearance, frames and options). Learned combat data and language are kept across profiles. Switching profiles reloads the interface."] =
    "Профили сохраняют список включённых модулей и все настройки модулей (оформление, рамки и параметры). Накопленные боевые данные и язык сохраняются между профилями. Переключение профиля перезагружает интерфейс.",
  ["Character: %s"] = "Персонаж: %s",
  ["Unknown"] = "Неизвестно",
  ["Active profile: %s"] = "Активный профиль: %s",
  ["After reload: %s"] = "После перезагрузки: %s",
  ["Active: %s  ->  After reload: %s"] = "Активен: %s  ->  После перезагрузки: %s",
  ["Click to manage character profiles and enabled modules."] =
    "Нажмите, чтобы управлять профилями персонажей и включёнными модулями.",
  ["THIS CHARACTER"] = "ЭТОТ ПЕРСОНАЖ",
  ["Active profile"] = "Активный профиль",
  ["Which profile this character uses. Default is shared across characters; choose this character's name or create a named profile for separate settings and enabled modules."] =
    "Какой профиль использует этот персонаж. Профиль «По умолчанию» общий для всех; выберите имя персонажа или создайте свой профиль для отдельных настроек и модулей.",
  ["%s (new character profile)"] = "%s (новый профиль персонажа)",
  ["Create a separate profile for %s (copying current settings) and reload the interface?"] =
    "Создать отдельный профиль для %s (скопировав текущие настройки) и перезагрузить интерфейс?",
  ["Switch this character to profile \"%s\" and reload the interface?"] =
    "Переключить этого персонажа на профиль «%s» и перезагрузить интерфейс?",
  ["Switch %s back to the shared Default profile and reload the interface?"] =
    "Вернуть %s на общий профиль «По умолчанию» и перезагрузить интерфейс?",
  ["Switch %s to its own profile \"%s\" and reload the interface?"] =
    "Переключить %s на собственный профиль «%s» и перезагрузить интерфейс?",
  ["Switch & reload"] = "Переключить",
  ["Switch back to Default (shared)"] = "Вернуться к общему профилю",
  ["Use %s's profile"] = "Использовать профиль %s",
  ["Use separate profile for this character"] = "Отдельный профиль для этого персонажа",
  ["MODULES IN THIS PROFILE"] = "МОДУЛИ В ЭТОМ ПРОФИЛЕ",
  ["Enable all"] = "Включить все",
  ["Disable all"] = "Выключить все",
  ["Reload UI to edit the newly selected profile."] =
    "Перезагрузите интерфейс, чтобы редактировать выбранный профиль.",
  ["Changes take effect after a reload of the interface."] =
    "Изменения вступят в силу после перезагрузки интерфейса.",
  ["Tick which modules run in this profile."] =
    "Отметьте модули, которые должны работать в этом профиле.",
  ["MANAGE PROFILES"] = "УПРАВЛЕНИЕ ПРОФИЛЯМИ",
  ["New profile"] = "Новый профиль",
  ["Create a named profile (e.g. Healer, Tank, Alt) and switch this character to it."] =
    "Создать именованный профиль (например, Лекарь, Танк, Альт) и переключить на него этого персонажа.",
  ["Copy current"] = "Копия текущего",
  ["Blank"] = "Пустой",
  ["Enter a profile name first."] = "Сначала введите название профиля.",
  ["A profile named \"%s\" already exists."] = "Профиль с названием «%s» уже существует.",
  ["Create profile \"%s\" (copying current settings), switch this character to it and reload?"] =
    "Создать профиль «%s» (копию текущих настроек), переключиться на него и перезагрузить интерфейс?",
  ["Create blank profile \"%s\" (defaults), switch this character to it and reload?"] =
    "Создать пустой профиль «%s» (по умолчанию), переключиться на него и перезагрузить интерфейс?",
  ["Create & reload"] = "Создать",
  ["Copy settings from"] = "Скопировать настройки из",
  ["Overwrite this profile's settings with a copy from another profile (keeps learned combat data)."] =
    "Заменить настройки этого профиля копией из другого профиля (накопленные боевые данные сохранятся).",
  ["Copy"] = "Копировать",
  ["Copy all settings from \"%s\" into \"%s\" and reload the interface? Learned combat data is kept."] =
    "Скопировать все настройки из «%s» в «%s» и перезагрузить интерфейс? Накопленные боевые данные сохранятся.",
  ["Copy & reload"] = "Копировать",
  ["(no other profiles)"] = "(нет других профилей)",
  ["Delete profile"] = "Удалить профиль",
  ["Remove a profile that is not currently in use. Default cannot be deleted."] =
    "Удалить профиль, который сейчас не используется. Профиль «По умолчанию» удалить нельзя.",
  ["Delete"] = "Удалить",
  ["Delete profile \"%s\"? Any character using it will fall back to Default."] =
    "Удалить профиль «%s»? Все персонажи с этим профилем вернутся к профилю «По умолчанию».",
  ["Deleted profile \"%s\"."] = "Профиль «%s» удалён.",
  ["(none to delete)"] = "(нечего удалять)",
  ["Reset profile"] = "Сбросить профиль",
  ["Reset all settings in profile \"%s\" to defaults and reload? Learned combat data is kept."] =
    "Сбросить все настройки профиля «%s» к значениям по умолчанию и перезагрузить? Накопленные боевые данные сохранятся.",
  ["Could not switch profile (%s)."] = "Не удалось переключить профиль (%s).",
  ["Could not create profile (%s)."] = "Не удалось создать профиль (%s).",
  ["Could not copy profile (%s)."] = "Не удалось скопировать профиль (%s).",
  ["Could not delete profile (%s)."] = "Не удалось удалить профиль (%s).",
  ["Profiles: %s"] = "Профили: %s",
  ["Character name is unavailable."] = "Имя персонажа недоступно.",
  ["Created and selected profile \"%s\" (copied from current). Use /reload to apply."] =
    "Создан и выбран профиль «%s» (копия текущего). Введите /reload для применения.",
  ["Selected profile \"%s\". Use /reload to apply."] = "Выбран профиль «%s». Введите /reload для применения.",
  ["Selected the shared Default profile. Use /reload to apply."] =
    "Выбран общий профиль «По умолчанию». Введите /reload для применения.",
  ["Copied settings from \"%s\" into \"%s\". Use /reload to apply."] =
    "Настройки скопированы из «%s» в «%s». Введите /reload для применения.",
  ["/upt profile opens Profiles; /upt profile list|char|default|use <name>|new <name>|copy <name>|delete <name>"] =
    "/upt profile открывает вкладку «Профили»; /upt profile list|char|default|use <имя>|new <имя>|copy <имя>|delete <имя>",

  -- журнал ошибок вкладки отладки
  ["Clear"] = "Очистить",
  ["Test"] = "Тест",
  ["Errors and blocked actions of this addon (%d)"] = "Ошибки и заблокированные действия этого аддона (%d)",
  ["Nothing caught since the last reload. Lua errors and \"blocked action\" reports that name this addon appear here with their stack."] =
    "С последней перезагрузки ничего не поймано. Ошибки Lua и сообщения о заблокированных действиях, упоминающие этот аддон, появятся здесь со стеком вызовов.",
  ["SPELL NUMBERS (SPELLDAMAGEINFO)"] = "ЧИСЛА ЗАКЛИНАНИЙ (SPELLDAMAGEINFO)",
  ["DOTS (DOTINFO)"] = "ПЕРИОДИЧЕСКИЙ УРОН (DOTINFO)",
  ["CAST PREDICTION"] = "ПРОГНОЗ ЗАКЛИНАНИЙ",
  ["HEAL PREDICTION"] = "ПРОГНОЗ ИСЦЕЛЕНИЯ",
  ["STATS AND BAG ARROWS (STATSINFO)"] = "ХАРАКТЕРИСТИКИ И СТРЕЛКИ СУМОК (STATSINFO)",
  ["POINTS AND SOUNDS (RESOURCEDING)"] = "ОЧКИ И ЗВУКИ (RESOURCEDING)",
  ["RANGE"] = "ДАЛЬНОСТЬ",
  ["PERFORMANCE"] = "ПРОИЗВОДИТЕЛЬНОСТЬ",
  ["FRAMES AND API"] = "РАМКИ И API",

  -- общие заголовки разделов вкладок
  ["FILL"] = "ЗАЛИВКА",
  ["OUTLINE"] = "КОНТУР",
  ["KILL ICON"] = "ЗНАЧОК УБИЙСТВА",
  ["ABSORB NUMBER"] = "ЧИСЛО ПОГЛОЩЕНИЯ",
  ["POSITION"] = "ПОЛОЖЕНИЕ",
  ["INDICATORS"] = "ИНДИКАТОРЫ",
  ["FEATURES"] = "ФУНКЦИИ",
  ["EXPERIMENTS (ON BY DEFAULT IN THIS BETA)"] = "ЭКСПЕРИМЕНТЫ (В ЭТОЙ БЕТЕ ВКЛЮЧЕНЫ ПО УМОЛЧАНИЮ)",

  -- переключатель стиля значков и группы значков убийства
  ["Art style"] = "Стиль значков",
  ["Style: %s"] = "Стиль: %s",
  ["Art style: %s."] = "Стиль значков: %s.",
  ["Art style: %s. /upt art 2d | pixel | classic"] = "Стиль значков: %s. /upt art 2d | pixel | classic",
  ["Stylized 2D"] = "Стилизованный 2D",
  ["Pixel Art"] = "Пиксель-арт",
  ["Switches Soul Shards, combo orbs, range marks, upgrade arrows and markers between Stylized 2D, Pixel Art and Classic. Takes effect at once."] =
    "Переключает осколки души, сферы серии, метки дальности, стрелки улучшений и маркеры между стилизованным 2D, пиксель-артом и классикой. Действует сразу.",
  ["Faceted skull"] = "Гранёный череп",
  ["Lethal crosshair"] = "Смертельный прицел",
  ["Execution blades"] = "Клинки казни",
  ["Crystal checkmark"] = "Кристальная галочка",
  ["Crystal cross"] = "Кристальный крест",
  ["Pixel skull"] = "Пиксельный череп",
  ["Pixel crosshair"] = "Пиксельный прицел",
  ["Pixel blades"] = "Пиксельные клинки",
  ["Pixel checkmark"] = "Пиксельная галочка",
  ["Pixel cross"] = "Пиксельный крест",
  ["Show what execute/finisher is watched and test its icon for 5 seconds."] =
    "Показать отслеживаемую способность добивания и проверить её значок в течение 5 секунд.",
  ["Manage profiles..."] = "Управление профилями...",
  ["Click to switch profile or manage character profiles."] =
    "Нажмите, чтобы переключить профиль или управлять профилями персонажей.",
  ["Changes saved. Type /reload to apply."] = "Изменения сохранены. Введите /reload для применения.",
  ["Profile \"%s\" reset to defaults. Type /reload to apply."] =
    "Профиль \"%s\" сброшен к стандартным настройкам. Введите /reload для применения.",
  ["%s settings reset to defaults. Type /reload to apply."] =
    "Настройки %s сброшены к стандартным. Введите /reload для применения.",
  ["Player health bar"] = "Полоса здоровья игрока",
  ["The same for the player frame (used by ShieldsInfo and HealPrediction). Empty: Blizzard's, or EllesmereUI's when it shows its own."] =
    "То же для рамки игрока (используется в ShieldsInfo и HealPrediction). Пусто: рамка Blizzard или EllesmereUI, если она показывает свою.",
  ["Each button runs the command written on it; the answer comes in the chat window. What the dump commands save is written to disk at logout or when you type /reload."] =
    "Каждая кнопка выполняет указанную на ней команду; ответ появляется в чате. Данные команд выгрузки сохраняются на диск при выходе из игры или после ввода /reload.",
  ["Type /reload in chat to reload the interface and save dumps to disk."] =
    "Введите /reload в чате, чтобы перезагрузить интерфейс и сохранить дампы на диск.",
  ["Reset all settings for %s? Type /reload in chat afterwards to apply. Module enable state, learned data and shared settings are kept."] =
    "Сбросить все настройки модуля %s? Затем введите /reload в чате для применения. Состояние модуля, накопленные данные и общие настройки сохранятся.",
  ["Profiles save which modules are enabled and all module settings (appearance, frames and options). Learned combat data and language are kept across profiles. Type /reload after switching profiles to apply."] =
    "Профили сохраняют список включённых модулей и все настройки модулей (оформление, рамки и параметры). Накопленные боевые данные и язык сохраняются между профилями. После переключения профиля введите /reload для применения.",
  ["Create a separate profile for %s (copying current settings)? Type /reload afterwards to apply."] =
    "Создать отдельный профиль для %s (скопировав текущие настройки)? Затем введите /reload для применения.",
  ["Switch this character to profile \"%s\"? Type /reload afterwards to apply."] =
    "Переключить этого персонажа на профиль «%s»? Затем введите /reload для применения.",
  ["Switch %s back to the shared Default profile? Type /reload afterwards to apply."] =
    "Вернуть %s на общий профиль «По умолчанию»? Затем введите /reload для применения.",
  ["Switch %s to its own profile \"%s\"? Type /reload afterwards to apply."] =
    "Переключить %s на собственный профиль «%s»? Затем введите /reload для применения.",
  ["Switch"] = "Переключить",
  ["Create profile \"%s\" (copying current settings) and switch this character to it? Type /reload afterwards to apply."] =
    "Создать профиль «%s» (копию текущих настроек) и переключить на него этого персонажа? Затем введите /reload для применения.",
  ["Create blank profile \"%s\" (defaults) and switch this character to it? Type /reload afterwards to apply."] =
    "Создать пустой профиль «%s» (по умолчанию) и переключить на него этого персонажа? Затем введите /reload для применения.",
  ["Create"] = "Создать",
  ["Copy all settings from \"%s\" into \"%s\"? Type /reload afterwards to apply. Learned combat data is kept."] =
    "Скопировать все настройки из «%s» в «%s»? Затем введите /reload для применения. Накопленные боевые данные сохранятся.",
  ["Reset all settings in profile \"%s\" to defaults? Type /reload afterwards to apply. Learned combat data is kept."] =
    "Сбросить все настройки профиля «%s» к значениям по умолчанию? Затем введите /reload для применения. Накопленные боевые данные сохранятся.",
  ["Type /reload to edit the newly selected profile."] =
    "Введите /reload, чтобы редактировать выбранный профиль.",
  ["Profile \"%s\" is already active."] = "Профиль «%s» уже активен.",
  ["The shared Default profile is already active."] = "Общий профиль «По умолчанию» уже активен.",

  -- 3-zone Settings UI shell, navigation groups, search & declarative cards
  ["Overview & Quick Style"] = "Обзор и стиль",
  ["Health Bars & Predictions"] = "Полосы здоровья и прогнозы",
  ["Action Bars"] = "Панели действий",
  ["Tooltips & Gear Upgrades"] = "Подсказки и улучшения снаряжения",
  ["Class HUD & Range"] = "Классовый HUD и дальность",
  ["Frames, Integrations & Profiles"] = "Рамки, интеграции и профили",
  ["Search all settings (Ctrl+F)..."] = "Поиск по всем настройкам (Ctrl+F)...",
  ["Search Results"] = "Результаты поиска",
  ["%d matching settings for \"%s\""] = "Найдено настроек: %d для «%s»",
  ["No matching settings"] = "Ничего не найдено",
  ["No options matched \"%s\". Try another word (for example: kill, mana, nameplate, arrow, glow, sound)."] =
    "По запросу «%s» ничего не найдено. Попробуйте другое слово (например: мана, табличка, стрелка, свечение, звук).",
  ["Showing top %d of %d matches. Type more letters to narrow down."] =
    "Показаны первые %d из %d совпадений. Введите больше букв, чтобы сузить поиск.",
  ["Clear search"] = "Очистить поиск",
  ["Go to section"] = "Перейти к разделу",
  ["Interactive panel — click Go to section."] = "Интерактивная панель — нажмите «Перейти к разделу».",
  ["Module switched off"] = "Модуль отключён",
  ["Module switched off — open section to enable and edit."] =
    "Модуль отключён — откройте раздел, чтобы включить и настроить.",
  ["Live Preview"] = "Предпросмотр",
  ["Live Preview: On"] = "Предпросмотр: Вкл",
  ["Live Preview: Off"] = "Предпросмотр: Выкл",
  ["Shows or hides the interactive Live Preview panel beside settings that support it."] =
    "Показывает или скрывает интерактивную панель предпросмотра рядом с поддерживающими её настройками.",
  ["Pick Frame"] = "Выбрать рамку",
  ["Click a health bar or portrait on screen to bind custom unit frames (ElvUI, Shadowed Unit Frames, etc.)."] =
    "Нажмите на полосу здоровья или портрет на экране, чтобы привязать сторонние рамки (ElvUI, Shadowed Unit Frames и др.).",
  ["Pick target health bar"] = "Выбрать полосу здоровья цели",
  ["Pick kill icon spot"] = "Выбрать место значка убийства",
  ["Pick focus health bar"] = "Выбрать полосу здоровья фокуса",
  ["Pick player health bar"] = "Выбрать полосу здоровья игрока",
  ["Open Frames page..."] = "Открыть страницу рамок...",
  ["Preset: %s"] = "Пресет: %s",
  ["Visual preset"] = "Визуальный пресет",
  ["Choose Minimal, Classic or Juicy with live animated previews to style every module consistently."] =
    "Выберите Minimal, Classic или Juicy с живым анимированным предпросмотром для единого стиля всех модулей.",
  ["Reset section"] = "Сбросить раздел",
  ["Reset settings in \"%s\" to defaults?"] = "Сбросить настройки раздела «%s» к значениям по умолчанию?",
  ["%s/%s: switch pane"] = "%s/%s: сменить панель",
  ["Cancel"] = "Отмена",
  ["Confirm"] = "Подтвердить",
  ["Look presets  v"] = "Пресеты стиля  v",
  ["Enable %s"] = "Включить %s",
  ["Hunter only. Settings are here for an alt."] = "Только для охотника. Настройки доступны здесь для альтернативного персонажа.",

  -- Overview, Appearance, Frames, Profiles & Debug pages
  ["Quick Setup & Dashboard"] = "Быстрая настройка и обзор",
  ["Apply a global visual preset, switch art style, or enable and disable modules for this profile."] =
    "Примените общий визуальный пресет, переключите стиль значков или включите и выключите модули этого профиля.",
  ["Quick Style & Art"] = "Стиль и оформление",
  ["Live animated preset picker"] = "Галерея пресетов с предпросмотром",
  ["Open preset gallery..."] = "Открыть галерею пресетов...",
  ["Global reduced motion (bar FX)"] = "Уменьшение анимации (эффекты полос)",
  ["Modules in This Profile"] = "Модули в этом профиле",
  ["All modules"] = "Все модули",
  ["Turn off all modules"] = "Отключить все модули",
  ["Global Bar Appearance"] = "Общее оформление полос",
  ["Shared opacity, marker geometry, font, outline and palette inherited by modules unless overridden."] =
    "Общие прозрачность, геометрия маркеров, шрифт, контур и палитра, наследуемые модулями при отсутствии переопределения.",
  ["Shared Typography & Geometry"] = "Общий шрифт и геометрия",
  ["Diamond"] = "Ромб",
  ["Advanced: Geometry, Font Path & Role Palette"] = "Дополнительно: геометрия, путь шрифта и палитра",
  ["Shared role palette & live sample"] = "Общая палитра ролей и образец",
  ["Reset shared appearance"] = "Сбросить общее оформление",
  ["Reset the shared global appearance (all modules) to product defaults? Per-module gameplay settings stay untouched."] =
    "Сбросить общее глобальное оформление (для всех модулей) к значениям по умолчанию? Игровые настройки модулей останутся без изменений.",
  ["Supported Frames & Picker"] = "Рамки и выбор на экране",
  ["Bind another unit frame or nameplate addon's health bars (ElvUI, DaylightUI, HydraUI, Plater, Platynator, EllesmereUI)."] =
    "Привязка полос здоровья другого аддона рамок или табличек (ElvUI, DaylightUI, HydraUI, Plater, Platynator, EllesmereUI).",
  ["Custom Unit Frame & Nameplate Paths"] = "Пользовательские пути рамок и табличек",
  ["Clear all custom frame paths and return to automatic unit frame and nameplate detection?"] =
    "Очистить все пользовательские пути рамок и вернуться к автоматическому определению?",
  ["Smooth Animated Bars"] = "Smooth Animated Bars",
  ["Let Smooth Animated Bars draw them"] = "Передать отрисовку в Smooth Animated Bars",
  ["Smooth Animated Bars draws now: %s."] = "Smooth Animated Bars сейчас рисует: %s.",
  ["Smooth Animated Bars draws none of these now."] = "Smooth Animated Bars сейчас не рисует ничего из этого.",
  ["This Character"] = "Этот персонаж",
  ["Manage Profiles"] = "Управление профилями",
  ["Character shortcut"] = "Быстрый выбор для персонажа",
  ["Pending profile change"] = "Ожидает смены профиля",
  ["Apply copy"] = "Применить копию",
  ["Remove selected profile"] = "Удалить выбранный профиль",
  ["Separate settings and enabled modules per character, or share the Default profile across characters."] =
    "Отдельные настройки и модули для каждого персонажа или общий профиль «По умолчанию».",
  ["Reset all settings in the selected profile to defaults? Type /reload afterwards to apply. Learned combat data is kept."] =
    "Сбросить все настройки выбранного профиля к значениям по умолчанию? Затем введите /reload. Накопленные боевые данные сохранятся.",
  ["Diagnostics & Debug"] = "Диагностика и отладка",
  ["Inspect caught Lua errors / blocked actions and run diagnostic slash commands with one click."] =
    "Просмотр перехваченных ошибок Lua и заблокированных действий, а также быстрый запуск диагностических команд.",
  ["Errors & Blocked Actions"] = "Ошибки и заблокированные действия",
  ["Addon error & blocked-action log"] = "Журнал ошибок и блокировок аддона",

  -- Module page titles, subtitles & card headers
  ["Where to Show"] = "Где показывать",
  ["DoTs, Bleeds & Kill Icons"] = "DoT, кровотечения и значки убийства",
  ["Marker Fill & Outline"] = "Заливка и контур маркера",
  ["Marker height"] = "Высота маркера",
  ["Vertical position"] = "Вертикальное положение",
  ["Visual Effects & Text"] = "Эффекты и текст",
  ["Wavy liquid front (target & focus)"] = "Волнистый край жидкости (цель и фокус)",
  ["School particles & crit gush"] = "Частицы школы и всплеск крита",
  ["Execute & Finisher Icon"] = "Значок добивания",
  ["Nameplates & Focus Appearance"] = "Оформление табличек и фокуса",
  ["Advanced: Behavior, Accuracy & Diagnostics"] = "Дополнительно: поведение, точность и диагностика",
  ["Advanced: Native Auras (Forever)"] = "Дополнительно: нативные ауры (Forever)",
  ["Cast & Channel Prediction"] = "Прогноз кастов и потоков",
  ["Predicted damage of your cast or channel in flight on target frames and nameplates, plus mana cost preview."] =
    "Прогноз урона применяемого или потокового заклинания на рамке цели и табличках, а также предпросмотр затрат маны.",
  ["Casts, Channels & Outline"] = "Касты, потоки и контур",
  ["School particles"] = "Частицы школы",
  ["Kill Icon"] = "Значок убийства",
  ["Text Labels"] = "Текстовые подписи",
  ["Nameplates & Finisher Preview"] = "Таблички и предпросмотр добивания",
  ["Advanced: Prediction, Talents & Auras"] = "Дополнительно: прогноз, таланты и ауры",
  ["Incoming Heals & HoTs"] = "Входящее исцеление и HoT",
  ["Incoming healing on player, target, focus, target-of-target, party, raid frames and nameplates."] =
    "Входящее исцеление на рамках игрока, цели, фокуса, цели цели, группы, рейда и табличках.",
  ["Behavior & Heals Over Time"] = "Поведение и лечение со временем",
  ["Visuals, Overheal & Numbers"] = "Оформление, избыточное лечение и числа",
  ["Heal-over-time particles"] = "Частицы лечения со временем",
  ["Other Healers & HoT Bar Styles"] = "Стили других лекарей и HoT",
  ["Advanced & Diagnostics"] = "Дополнительно и диагностика",
  ["Absorb Shields"] = "Щиты поглощения",
  ["The remaining absorb of a shield on your unit frames and nameplates."] =
    "Оставшееся поглощение щита на ваших рамках и табличках.",
  ["Fill, Color & Animations"] = "Заливка, цвет и анимации",
  ["Absorb spark flash & glass shatter"] = "Вспышка поглощения и осколки стекла",
  ["Weakened Soul 15s recovery (priests)"] = "Восстановление «Ослабленной души» 15 с (жрецы)",
  ["Absorb Number"] = "Число поглощения",
  ["Advanced: Shared Appearance"] = "Дополнительно: общее оформление",
  ["Shields appearance override (font, opacity, RGB)"] = "Переопределение стиля щитов (шрифт, прозрачность, RGB)",
  ["Button Numbers & Efficiency"] = "Числа на кнопках и эффективность",
  ["Damage, healing and per-cost efficiency numbers directly on your action buttons."] =
    "Урон, исцеление и эффективность на единицу ресурса прямо на кнопках панели действий.",
  ["Numbers on Action Buttons"] = "Числа на кнопках действий",
  ["What to Show on Buttons"] = "Что показывать на кнопках",
  ["Calculations & Cast History"] = "Расчёты и история применений",
  ["Advanced: Interface Language"] = "Дополнительно: язык интерфейса",
  ["Spell Tooltip Details"] = "Подробности в подсказках заклинаний",
  ["Damage/healing breakdown and per-cost efficiency line added to spell tooltips."] =
    "Разбор урона/исцеления и строка эффективности на единицу ресурса в подсказках заклинаний.",
  ["Spell Tooltip Lines"] = "Строки подсказки заклинаний",
  ["Action bar numbers & calculations"] = "Числа на панелях и расчёты",
  ["Open Button Numbers"] = "Открыть числа на кнопках",
  ["Trigger & Lethal Glows"] = "Подсветка проков и смертельных ударов",
  ["Glows action bar buttons for execute windows, reactive procs, dispels and lethal direct-damage spells."] =
    "Подсвечивает кнопки действий для фаз добивания, реактивных способностей, рассеиваний и смертельных заклинаний.",
  ["Trigger Groups & Thresholds"] = "Группы подсветки и пороги",
  ["Execute-type spells"] = "Заклинания добивания",
  ["Heal for a low-health friend"] = "Лечение союзника с низким здоровьем",
  ["Glow Style & Colors"] = "Стиль и цвета подсветки",
  ["Individual Trigger Rules"] = "Отдельные правила подсветки",
  ["Show all classes"] = "Показать все классы",
  ["No static Forever spells are listed for this class; priced spells found on your action bars appear below. Tick Show all classes to browse other classes."] =
    "Для этого класса нет статического списка заклинаний Forever; оценённые заклинания с ваших панелей появятся ниже. Включите «Показать все классы», чтобы просмотреть остальные.",
  ["Advanced: Diagnostics"] = "Дополнительно: диагностика",
  ["Every button that holds one of the spells glows for six seconds, whatever your target is, so the look can be judged without waiting for a low-health enemy."] =
    "Каждая кнопка с одним из этих заклинаний светится 6 секунд независимо от цели, чтобы можно было сразу оценить вид подсветки.",
  ["Item Comparison & Stat Weights"] = "Сравнение предметов и веса характеристик",
  ["Stat deltas against equipped gear, hit/expertise caps, trinket effects, consumables and ForeverSim spec ratings."] =
    "Разница характеристик с надетой экипировкой, капы меткости/мастерства, аксессуары, расходуемые и рейтинги ForeverSim.",
  ["In the Item's Tooltip"] = "В подсказке предмета",
  ["Specs to Rate"] = "Оцениваемые специализации",
  ["Advanced: Icon Legend, Weights & Diagnostics"] = "Дополнительно: легенда значков, веса и диагностика",
  ["Character stat probe"] = "Диагностика характеристик персонажа",
  ["Upgrade Badges (Bags, Loot, Quests)"] = "Стрелки улучшений (сумки, добыча, задания)",
  ["Green upgrade arrows, red downgrade arrows and beneficiary spec icons on bags, loot, rolls, merchants and quests."] =
    "Зелёные стрелки улучшения, красные стрелки ухудшения и значки специализаций на сумках, добыче, розыгрышах, торговцах и заданиях.",
  ["Where Upgrade Badges Show"] = "Где показывать стрелки улучшений",
  ["Corner, Nudge & Arrow Size"] = "Угол, сдвиг и размер стрелки",
  ["Each spec of your class rates the item against what you wear using ForeverSim stat weights (healer specs use an approximate shared model marked \"(approx.)\"). Hit (17% spell / 8% melee & ranged) and expertise (6.5%) stop counting past cap. Green up arrows mean an outright upgrade for at least one rated spec with none worse; red down arrows mean strictly worse for every spec."] =
    "Каждая специализация вашего класса сравнивает предмет с надетым по весам ForeverSim (для лекарей используется общая приближённая модель с пометкой «(approx.)»). Меткость (17% заклинания / 8% ближний и дальний бой) и мастерство (6,5%) выше капа не учитываются. Зелёная стрелка вверх означает явное улучшение хотя бы для одной специализации без ухудшения для остальных; красная вниз — хуже для всех.",
  ["Resources & Audio Cues"] = "Ресурсы и звуковые сигналы",
  ["A sound when combo points fill, dots and shard diamonds under the target, and mana cues."] =
    "Звуковой сигнал при заполнении серии приёмов, точки и ромбы осколков под целью, а также сигнал уровня маны.",
  ["Finisher & Audio Cues"] = "Завершающий приём и звуки",
  ["Combo Points & Nameplate Dots"] = "Очки серии и точки на табличке",
  ["Animate combo dots & shards"] = "Анимация очков серии и осколков",
  ["Warlock Soul Shards"] = "Осколки души чернокнижника",
  ["Mana Threshold Alert"] = "Оповещение об уровне маны",
  ["Advanced: Appearance"] = "Дополнительно: оформление",
  ["ResourceDing Appearance Override"] = "Переопределение оформления ResourceDing",
  ["Reset all Resources & Audio Cues settings (including its appearance override) to defaults?"] =
    "Сбросить все настройки «Ресурсы и звуковые сигналы» (включая оформление) к значениям по умолчанию?",
  ["Curved HUD (IceHUD)"] = "Изогнутый HUD (IceHUD)",
  ["Preview 10 s"] = "Предпросмотр 10 с",
  ["Player Bar"] = "Полоса игрока",
  ["Target Bar"] = "Полоса цели",
  ["Focus Bar"] = "Полоса фокуса",
  ["Target of Target (Experimental)"] = "Цель цели (экспериментально)",
  ["Segment Colors & Opacity"] = "Цвета и прозрачность сегментов",
  ["Advanced: Kill Icon Position"] = "Дополнительно: положение значка убийства",
  ["Advanced: Status & Compatibility"] = "Дополнительно: статус и совместимость",
  ["Live IceHUD Bar Status"] = "Текущее состояние полос IceHUD",
  ["Reset all IceHUD overlay settings to defaults?"] =
    "Сбросить все настройки наложений IceHUD к значениям по умолчанию?",
  ["Target Range Indicator"] = "Индикатор дальности цели",
  ["Mark Size & Position"] = "Размер и положение метки",
  ["Action Bar Dimming"] = "Затемнение панелей действий",
  ["Measuring Spell"] = "Заклинание измерения",
  ["Out-of-Range Dimming (Range)"] = "Затемнение вне дальности (Range)",
  ["Target range mark settings"] = "Настройки метки дальности на цели",
  ["Open Target Range"] = "Открыть индикатор дальности",
  ["Reset all Target Range Indicator settings to defaults?"] =
    "Сбросить все настройки индикатора дальности цели к значениям по умолчанию?",
  ["Hunter Range Ladder"] = "Шкала дальности охотника",
  ["Position & Attachment"] = "Положение и привязка",
  ["Indicators"] = "Индикаторы",
  ["Range & Hawk Eye"] = "Дальность и «Орлиный глаз»",
  ["Advanced: Rail Appearance"] = "Дополнительно: оформление шкалы",
  ["Hunter Range Rail Appearance"] = "Оформление шкалы дальности охотника",
  ["Reset all Hunter Range Ladder settings (including rail appearance) to defaults?"] =
    "Сбросить все настройки шкалы дальности охотника (включая оформление) к значениям по умолчанию?",

  -- Redesign visual polish strings
  ["Art: %s"] = "Стиль: %s",
  ["Preview: On"] = "Превью: Вкл",
  ["Preview: Off"] = "Превью: Выкл",
  ["Presets"] = "Пресеты",
  ["Mock · silent"] = "Образец · тихо",
  ["%d modules"] = "Модулей: %d",
  ["%d active"] = "Активно: %d",
  ["%d options"] = "Опций: %d",
  ["Enabled"] = "Вкл",
  ["Reload pending"] = "Нужен /reload",
  ["Open"] = "Открыть",
  ["Active"] = "Активно",
  ["Calm"] = "Спокойный",
  ["Crisp"] = "Чёткий",
  ["Expressive"] = "Яркий",
  ["Flat translucent fills, no pulses, subtle kill icons, low distraction."] =
    "Плоские полупрозрачные заливки без пульсации и сдержанные значки.",
  ["Striped fills, dashed outlines, Blizzard-style bars and readable labels."] =
    "Полосатые заливки, пунктирные контуры и чёткие подписи.",
  ["Animated FX fills, school particles, sparks and expressive kill cues."] =
    "Анимированные FX-заливки, частицы школ, искры и яркие сигналы добивания.",
  ["Visual Preset & Art Style"] = "Визуальный пресет и стиль",
  ["Pick a global visual preset, switch icon art style, or enable and jump straight into any module."] =
    "Выберите общий пресет, переключите стиль значков или откройте любой модуль.",
  ["Preset gallery..."] = "Галерея пресетов...",
  ["Toggle switches take full effect after /reload."] =
    "Переключатели полностью вступают в силу после /reload.",
  ["All classes"] = "Все классы",
  ["Class: %s"] = "Класс: %s",
  ["Frames & Profiles"] = "Рамки и профили",
  ["Upgrade Badges"] = "Стрелки улучшений",
  ["Liquid animations"] = "Жидкая анимация",
  ["DoTs, casts, incoming heals and absorb shields flow as living liquids in the look of their school: fire flickers, frost creeps, blood beats and gushes. Ticks and hits rock them. One switch for the target, focus and player frames and nameplates. It replaces the fill styles and the single effects (shine, spark, stripes), keeps the particles' icons (blood drops, skulls, flames, snowflakes, green pluses, shields), and stays still while reduced motion is on."] = "Периодический урон, заклинания, входящее лечение и поглощающие щиты текут как живые жидкости в облике своей школы: огонь мерцает, лёд ползёт, кровь пульсирует и брызжет. Тики и удары их раскачивают. Один переключатель для рамок цели, фокуса и игрока и для индикаторов здоровья. Заменяет стили заливки и отдельные эффекты (блик, искра, полосы), сохраняет значки частиц (капли крови, черепа, огоньки, снежинки, зелёные плюсы, щиты) и не работает при уменьшенной анимации.",
  ["DoTs, casts and heals flow as fire, frost, blood or shadow. Still while reduced motion is on."] = "Урон, заклинания и лечение текут огнём, льдом, кровью или тьмой. Не работает при уменьшенной анимации.",
  ["Liquid animations draw this themselves. Switch them off to use it."] = "Это рисует сама жидкая анимация. Выключите её, чтобы использовать эту настройку.",
  ["Look & Animations"] = "Вид и анимация",
  ["Show all %d settings"] = "Показать все настройки (%d)",
  ["All settings (%d)"] = "Все настройки (%d)",
  ["Essentials only"] = "Только основное",
  ["Nameplate kill icon"] = "Значок убийства на индикаторе",
  ["Nameplate kill icon size"] = "Размер значка убийства на индикаторе",
  ["Living liquid bars, feedback & 2D icons"] = "Живые жидкие полосы, отклик и 2D-значки",
  ["DoTs, casts & heals flow as liquids: fire flickers, frost creeps, shadow smokes"] = "Урон, заклинания и лечение текут как жидкости: огонь мерцает, лёд ползёт, тьма дымит",
  ["Every tick rocks the bar; bleeds beat like a heart and gush on a crit"] = "Каждый тик раскачивает полосу; кровотечения бьются как сердце и брызжут при крите",
  ["Liquid wave strength"] = "Сила волн жидкости",
  ["How far the front of a liquid swings and how hard ticks and hits rock it. At 0 it flows with a straight, calm front."] = "Насколько сильно колышется край жидкости и как её раскачивают тики и удары. При 0 она течёт с ровным спокойным краем.",
  ["/upt preset undo brings your previous settings back."] = "/upt preset undo вернёт прежние настройки.",
  ["Applied global preset: %s."] = "Применён общий набор: %s.",
  ["Apply %s"] = "Применить: %s",
  ["Apply Juicy"] = "Применить: Яркий",
  ["Custom"] = "Свой",
  ["DoesItDiePlus — Choose Your Visual Preset"] = "DoesItDiePlus — выберите вид",
  ["IceHUD_DIDP_Bridge is loaded, so this built-in integration is standing down."] = "Загружен IceHUD_DIDP_Bridge, поэтому встроенная интеграция отключена.",
  ["Keep current settings"] = "Оставить как есть",
  ["Language"] = "Язык",
  ["New: ready-made visual presets. Your settings are unchanged; /upt preset shows them."] = "Новое: готовые наборы оформления. Ваши настройки не изменены; /upt preset покажет их.",
  ["Restore my previous settings"] = "Вернуть прежние",
  ["Switched off."] = "Выключено.",
  ["There are no settings from before a preset to restore."] = "Нет настроек, сохранённых до применения набора.",
  ["Tip: You can still customize individual modules in /upt afterwards."] = "Совет: отдельные модули потом можно настроить в /upt.",
  ["Your settings from before the preset are back."] = "Настройки, бывшие до набора, восстановлены.",
  ["Backed by SpellDamageInfo. Weapon, reduction and cast-history toggles on Action Bars > Button Numbers & Efficiency apply to spell tooltips as well."] = "Переключатели оружия, снижения урона и истории на странице чисел панелей действуют и для подсказок заклинаний.",
  ["Jump to Action Bars > Button Numbers & Efficiency to configure button overlays, weapon math and cast history."] = "Перейти к числам на панелях: наложения, расчёт оружия и история применений.",
  ["Liquids on nameplates at once"] = "Жидкостей на индикаторах сразу",
  ["Every DoT, cast, heal or shield on a nameplate is a liquid of its own. The ones over this number keep their flat fill. Lower it if many enemies cost you frames; your target, focus and own frame are not counted."] = "Каждый периодический эффект, заклинание, лечение или щит на индикаторе - отдельная жидкость. Всё сверх этого числа остаётся плоской заливкой. Уменьшите, если из-за толпы врагов падает частота кадров; цель, фокус и ваша рамка не считаются.",
  ["Compare Minimal, Classic and Juicy side by side with live animated unit frame and nameplate previews."] = "Сравните минималистичный, классический и яркий вид рядом, с живым показом рамки и индикатора.",
  ["Visual preset, Art style & Reduced motion"] = "Вид, стиль графики и меньше движения",
  ["Choose Minimal, Classic or Juicy across all modules, switch 2D / Pixel / Classic art style, or toggle global reduced motion."] = "Выберите минималистичный, классический или яркий вид для всех модулей, стиль графики (2D / пиксели / классика) или уменьшите движение везде.",
  ["Enable or disable modules"] = "Включение и выключение модулей",
  ["Toggle any module on or off for this profile, or jump straight to its settings page."] = "Включайте и выключайте модули профиля или переходите прямо к их страницам.",
  ["Modules that use the shared appearance layer (Shields, ResourceDing, Hunter Range, previews) inherit these defaults. Individual bar textures (77 fill patterns + LibSharedMedia) live on each Health Bars page."] = "Модули с общим оформлением (щиты, ResourceDing, дальность охотника, предпросмотры) берут эти значения. Текстуры полос (77 узоров + LibSharedMedia) - на страницах полос здоровья.",
  ["How see-through shared overlays and markers are."] = "Насколько прозрачны общие наложения и метки.",
  ["Default marker shape for shared marker displays."] = "Форма общих меток по умолчанию.",
  ["Default font size in pixels for shared labels."] = "Размер шрифта общих надписей в пикселях.",
  ["Outline weight for shared text labels."] = "Толщина контура общих надписей.",
  ["Global scale multiplier for shared markers."] = "Общий множитель размера меток.",
  ["Reduced motion (markers & orbs)"] = "Меньше движения (метки и сферы)",
  ["Limits animations (pulses, glides, sweeps) for shared marker layers and Hunter Range dots. Bar FX animations use the toggle on Quick Setup & Dashboard."] = "Ограничивает анимации (пульс, скольжение, проходы) общих меток и точек охотника. Для эффектов полос есть переключатель на главной странице.",
  ["Custom WoW font path (e.g. Fonts\\FRIZQT__.TTF)."] = "Свой путь к шрифту WoW (например, Fonts\\FRIZQT__.TTF).",
  ["Edit shared RGB role colors (accent, damage, heal, absorb, good, bad, resource, distance) and preview live sample widgets."] = "Общие цвета по ролям (акцент, урон, лечение, поглощение, хорошо, плохо, ресурс, дальность) с живыми примерами.",
  ["On: where Smooth Animated Bars already draws DoTs, heals, shields or mana cost, this addon hides its own copy of them there (kill icons, numbers and the rest stay). Off: this addon draws its own everywhere."] = "Вкл.: где Smooth Animated Bars уже рисует эффекты, лечение, щиты или расход маны, аддон скрывает там свои (значки убийства, числа и прочее остаются). Выкл.: аддон везде рисует сам.",
  ["One-click switch between the shared Default profile and this character's own profile."] = "Переключение одним щелчком между общим профилем Default и профилем этого персонажа.",
  ["Type /reload in chat to apply the selected profile."] = "Введите /reload в чат, чтобы применить выбранный профиль.",
  ["Create a named profile (e.g. Healer, Tank, Alt) copying current settings or starting blank, and switch this character to it."] = "Создаёт профиль с именем (например, Лекарь, Танк) из текущих настроек или пустой и переключает на него персонажа.",
  ["Choose a source profile to copy settings from into the selected profile (keeps learned combat data)."] = "Выберите профиль, из которого копировать настройки в выбранный (изученные боевые данные сохраняются).",
  ["Overwrite this profile's settings with a copy from the chosen profile (keeps learned combat data)."] = "Заменяет настройки этого профиля копией из выбранного (изученные боевые данные сохраняются).",
  ["Choose an unused profile to remove. Default and the active profile cannot be deleted."] = "Выберите неиспользуемый профиль для удаления. Default и активный профиль удалить нельзя.",
  ["Permanently remove the selected unused profile. Characters using it fall back to Default."] = "Навсегда удаляет выбранный неиспользуемый профиль. Его персонажи вернутся к Default.",
  ["The diagnostic commands of every part, as buttons."] = "Команды диагностики всех частей в виде кнопок.",
  ["Each button below runs the command written on it; the answer comes in the chat window. What the dump commands save is written to disk at logout or when you type /reload."] = "Каждая кнопка выполняет написанную на ней команду; ответ появится в чате. Данные команд dump записываются на диск при выходе или по /reload.",
  ["Copyable stack trace log of Lua errors and blocked actions mentioning this addon since the last reload."] = "Копируемый журнал ошибок Lua и заблокированных действий этого аддона с последней перезагрузки.",
})
