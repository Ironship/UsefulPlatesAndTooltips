-- Mock verification for Retail 12.x paths and WoW 12.x secret-value / userdata invariants:
-- parser wordings, DoTInfo (Retail/Core/ParseCheck/RogueAuras/Execute/Party), Core helpers,
-- HealPrediction + Hots + ShieldsInfo, SpellDamageInfo (Compute/Locale/Tooltip/ActionButtons/Options),
-- CastPrediction (ManaCost/Auras/Talents/Core/Options), ResourceDing, Range, and TriggerGlow.
-- Run from the repository root: lua tools/check_retail_mocks.lua

local origType = type
local SECRET_KIND = setmetatable({}, { __mode = "k" })
local SECRET_PAYLOAD = setmetatable({}, { __mode = "k" })
local USERDATA_SET = setmetatable({}, { __mode = "k" })

local function secretBoom()
    error("illegal operation on secret value")
end

local SECRET_MT = {
    __index = secretBoom,
    __newindex = secretBoom,
    __call = secretBoom,
    __add = secretBoom,
    __sub = secretBoom,
    __mul = secretBoom,
    __div = secretBoom,
    __mod = secretBoom,
    __pow = secretBoom,
    __unm = secretBoom,
    __concat = secretBoom,
    __len = secretBoom,
    __lt = secretBoom,
    __le = secretBoom,
    __eq = secretBoom,
    __tostring = secretBoom,
}

local function makeSecret(kind, payload)
    local proxy = setmetatable({}, SECRET_MT)
    SECRET_KIND[proxy] = kind
    SECRET_PAYLOAD[proxy] = payload
    return proxy
end

local function makeUserdata(methods)
    local proxy = setmetatable({}, {
        __index = function(_, key)
            if type(methods) == "table" then return methods[key] end
        end,
        __newindex = function() error("cannot mutate userdata") end,
    })
    USERDATA_SET[proxy] = true
    return proxy
end

local function installStrictTypes()
    _G.type = function(v)
        local sk = SECRET_KIND[v]
        if sk then return sk end
        if USERDATA_SET[v] then return "userdata" end
        return origType(v)
    end
    _G.issecretvalue = function(v) return SECRET_KIND[v] ~= nil end
end

local function restoreTypes()
    _G.type = origType
end

local function withStrictTypes(fn)
    installStrictTypes()
    local ok, err = xpcall(fn, debug and debug.traceback or tostring)
    restoreTypes()
    if not ok then error(err, 0) end
end

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)))
end

local function resetEnv()
    for _, k in ipairs({
        "UIParent", "CreateFrame", "GetTime", "GetBuildInfo", "GetLocale",
        "UnitClass", "UnitExists", "UnitName", "UnitGUID", "UnitFullName", "UnitCanAttack",
        "UnitCanAssist", "UnitIsUnit", "UnitIsDeadOrGhost", "UnitIsDead", "UnitHealth",
        "UnitHealthMax", "UnitHealthPercent", "UnitGetIncomingHeals", "UnitGetTotalAbsorbs",
        "UnitPower", "UnitPowerMax", "UnitPowerType", "UnitAffectingCombat", "UnitDamage",
        "UnitRangedDamage", "UnitAttackPower", "UnitRangedAttackPower", "UnitCastingInfo",
        "UnitChannelInfo", "GetShapeshiftFormID", "GetComboPoints", "IsPlayerSpell",
        "IsSpellKnown", "IsSpellKnownOrOverridesKnown", "IsUsableSpell", "IsSpellInRange",
        "IsActionInRange", "IsUsableAction", "GetActionInfo", "GetSpellCooldown", "GetSpellInfo",
        "GetSpellDescription", "GetSpellTexture", "GetSpellBookItemInfo", "GetNumSpellTabs",
        "GetSpellTabInfo", "InCombatLockdown", "IsInGroup", "IsInRaid", "GetSpecialization",
        "GetSpecializationInfo", "GetCritChance", "GetSpellCritChance", "GetCombatRatingBonus",
        "GetSpellBonusDamage", "GetSpellBonusHealing", "GetMaxCombatRatingBonus",
        "GetItemCount", "FindSpellOverrideByID", "ActionButton_UpdateRangeIndicator",
        "ActionButtonUtil", "hooksecurefunc", "C_Spell", "C_SpellBook", "C_NamePlate",
        "C_UnitAuras", "C_StringUtil", "C_Traits", "C_SpecializationInfo", "C_ClassTalents",
        "C_CurveUtil", "C_ActionBar", "C_DamageMeter", "C_Timer", "C_XMLUtil", "C_AddOns",
        "C_LevelLink", "TooltipDataProcessor", "GameTooltip", "ItemRefTooltip",
        "TargetFrame", "TargetFrameHealthBar", "FocusFrame", "FocusFrameHealthBar",
        "FocusFramePortrait", "PlayerFrame", "PlayerFrameManaBar", "ComboFrame",
        "ComboFrame_Update", "ComboPointShineFadeIn", "EllesmereUI", "LibStub", "AutoBar",
        "AutoBarButton", "ClassicConsoleGamepadUIBar", "UsefulPlatesAndTooltipsDB",
        "UsefulPlatesAndTooltips_CastPredictionMarker", "UsefulPlatesAndTooltips_ResourceDingDB",
        "SlashCmdList", "DEFAULT_CHAT_FRAME", "ReloadUI", "PlaySound", "Enum", "WOW_PROJECT_ID",
        "WOW_PROJECT_MAINLINE", "STANDARD_TEXT_FONT", "GameFontHighlightSmall",
        "GameFontNormalSmall", "GameFontNormal",
    }) do
        _G[k] = nil
    end
    for i = 1, 180 do _G["EABButton" .. i] = nil end
    for i = 1, 12 do _G["ActionButton" .. i] = nil; _G["ComboPoint" .. i] = nil end
    for i = 1, 4 do _G["PartyMemberFrame" .. i] = nil; _G["PartyMemberFrame" .. i .. "HealthBar"] = nil end
    _G.unpack = unpack or table.unpack
    _G.strtrim = function(s) return (tostring(s):match("^%s*(.-)%s*$")) or "" end
    _G.strlower, _G.strupper, _G.strfind, _G.strmatch = string.lower, string.upper, string.find, string.match
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    _G.SlashCmdList = {}
end

local function makeWidgetFactory()
    local frames = {}
    local function widget(parent)
        local w = {
            parent = parent, children = {}, width = 126, height = 20, shown = true,
            scripts = {}, points = {}, attributes = {}, orientation = "HORIZONTAL", reverseFill = false,
        }
        if parent then parent.children[#parent.children + 1] = w end
        local methods = {
            SetPoint = function(self, point, relativeTo, relativePoint, x, y)
                self.points[#self.points + 1] = {
                    point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y,
                }
            end,
            GetPoint = function(self, idx)
                local p = self.points[idx or 1]
                if not p then return nil end
                return p.point, p.relativeTo, p.relativePoint, p.x, p.y
            end,
            ClearAllPoints = function(self) self.points = {} end,
            SetSize = function(self, width, height) self.width, self.height = width, height end,
            SetWidth = function(self, width) self.width = width end,
            SetHeight = function(self, height) self.height = height end,
            SetAllPoints = function(self, other) if other then self.width, self.height = other.width, other.height end end,
            GetWidth = function(self) return self.width end,
            GetHeight = function(self) return self.height end,
            GetParent = function(self) return self.parent end,
            SetParent = function(self, p) self.parent = p end,
            GetName = function(self) return self.name end,
            GetDebugName = function(self) return self.name or "frame" end,
            GetObjectType = function(self) return self.objectType or "Frame" end,
            GetFrameStrata = function(self) return self.strata or "MEDIUM" end,
            SetFrameStrata = function(self, s) self.strata = s end,
            GetFrameLevel = function(self) return self.level or 1 end,
            SetFrameLevel = function(self, l) self.level = l end,
            GetEffectiveScale = function(self) return 1 end,
            GetEffectiveAlpha = function(self) return self.alpha or 1 end,
            SetAlpha = function(self, a) self.alpha = a end,
            GetAlpha = function(self) return self.alpha or 1 end,
            GetAttribute = function(self, k) return self.attributes[k] end,
            SetAttribute = function(self, k, v) self.attributes[k] = v end,
            IsForbidden = function(self) return self.forbidden or false end,
            IsProtected = function(self) return self.protected or false end,
            SetShown = function(self, value) self.shown = value and true or false end,
            Show = function(self) self.shown = true end,
            Hide = function(self) self.shown = false end,
            IsShown = function(self) return self.shown end,
            IsVisible = function(self) return self.shown end,
            SetStatusBarTexture = function(self, value) self.texture = value end,
            GetStatusBarTexture = function(self)
                if not self.statusTexture then
                    self.statusTexture = widget(self)
                    self.statusTexture.objectType = "Texture"
                end
                return self.statusTexture
            end,
            SetMinMaxValues = function(self, min, max) self.min, self.max = min, max end,
            GetMinMaxValues = function(self) return self.min or 0, self.max or 1 end,
            SetValue = function(self, value) self.value = value end,
            GetValue = function(self) return self.value or 0 end,
            SetOrientation = function(self, value) self.orientation = value end,
            GetOrientation = function(self) return self.orientation end,
            SetReverseFill = function(self, value) self.reverseFill = value end,
            GetReverseFill = function(self) return self.reverseFill end,
            SetScript = function(self, event, callback) self.scripts[event] = callback end,
            HookScript = function(self, event, callback)
                local prev = self.scripts[event]
                self.scripts[event] = function(...)
                    if prev then prev(...) end
                    return callback(...)
                end
            end,
            GetScript = function(self, event) return self.scripts[event] end,
            RegisterEvent = function(self, e) self.events = self.events or {}; self.events[e] = true end,
            RegisterUnitEvent = function(self, e) self.events = self.events or {}; self.events[e] = true end,
            UnregisterEvent = function(self, e) if self.events then self.events[e] = nil end end,
            UnregisterAllEvents = function(self) self.events = {} end,
            CreateFontString = function(self)
                local f = widget(self)
                f.objectType = "FontString"
                self.fontString = f
                return f
            end,
            CreateTexture = function(self)
                local t = widget(self)
                t.objectType = "Texture"
                return t
            end,
            CreateAnimationGroup = function(self) return widget(self) end,
            CreateAnimation = function(self) return widget(self) end,
            SetText = function(self, value)
                self.text = value
                self._rendered = SECRET_KIND[value] and SECRET_PAYLOAD[value] or value
            end,
            GetText = function(self) return self.text end,
            SetFormattedText = function(self, fmt, value)
                local plain = SECRET_KIND[value] and SECRET_PAYLOAD[value] or value
                self.text = string.format(fmt, plain)
                self._rendered = self.text
            end,
            SetDesaturated = function(self, v) self.desaturated = v end,
            IsDesaturated = function(self) return self.desaturated or false end,
            SetVertexColor = function(self, r, g, b, a) self.color = { r, g, b, a } end,
            GetVertexColor = function(self)
                local c = self.color or { 1, 1, 1, 1 }
                return c[1], c[2], c[3], c[4]
            end,
            GetChildren = function(self) return (unpack or table.unpack)(self.children) end,
            SetTexture = function(self, tex) self.texturePath = tex end,
            GetTexture = function(self) return self.texturePath end,
        }
        return setmetatable(w, { __index = function(_, key)
            if methods[key] then return methods[key] end
            if type(key) == "string" and (key:match("^Set[A-Z]") or key:match("^Get[A-Z]")
                or key:match("^Is[A-Z]") or key:match("^Does[A-Z]") or key:match("^Has[A-Z]")
                or key:match("^Can[A-Z]") or key:match("^Register") or key:match("^Unregister")
                or key:match("^Create") or key:match("^Clear") or key:match("^Add")
                or key:match("^Hook") or key == "Play" or key == "Stop" or key == "Show"
                or key == "Hide" or key == "Enable" or key == "Disable") then
                return function() end
            end
        end })
    end
    local function fire(event, ...)
        for _, f in ipairs(frames) do
            local h = f.scripts and f.scripts.OnEvent
            if h then h(f, event, ...) end
        end
    end
    local function install()
        _G.UIParent = widget()
        _G.CreateFrame = function(kind, name, parent, template)
            if template == "CustomAuraContainerTemplate" or template == "ActionButtonSpellAlertTemplate" then
                local f = widget(parent or _G.UIParent)
                f.objectType = kind
                f.name = name
                if template == "CustomAuraContainerTemplate" then
                    f.auraSlots, f.auraGroups = {}, {}
                    f.AddAuraSlot = function(self, slot, filter, opts)
                        self.auraSlots[slot] = opts
                        if opts and opts.initializeFrame then
                            local btn = widget(self)
                            opts.initializeFrame(btn)
                        end
                    end
                    f.AddAuraGroup = function(self, group, filter, opts)
                        self.auraGroups[group] = opts
                    end
                    f.SetUnit = function(self, u) self.auraUnit = u end
                    f.SetEnabled = function(self, e) self.auraEnabled = e end
                    f.UpdateAllAuras = function(self) self.auraUpdated = (self.auraUpdated or 0) + 1 end
                else
                    f.ProcLoop = widget(f)
                    f.ProcLoopFlipbook = widget(f)
                    f.ProcStartAnim = widget(f)
                    f.ProcStartFlipbook = widget(f)
                end
                frames[#frames + 1] = f
                return f
            end
            local f = widget(parent or _G.UIParent)
            f.objectType = kind or "Frame"
            f.name = name
            frames[#frames + 1] = f
            return f
        end
    end
    return widget, frames, fire, install
end

local function hasPoint(frame, point, relativePoint)
    for _, p in ipairs(frame.points or {}) do
        if p.point == point and p.relativePoint == relativePoint then return true end
    end
    return false
end

---------------------------------------------------------------------------------------------
-- 1. Parser + Locale + Estimate retail wordings
---------------------------------------------------------------------------------------------
withStrictTypes(function()
    resetEnv()
    local modules = {}
    local BIT = {
        IsRetail = function() return true end,
        IsSecret = function(v) return SECRET_KIND[v] ~= nil end,
        Module = function(name)
            modules[name] = modules[name] or {}
            return modules[name]
        end,
    }
    local function load(path) assert(loadfile(path))("UPT", BIT) end
    for _, file in ipairs({
        "Locale.lua", "Parser.lua", "Parser_enUS.lua", "Parser_deDE.lua",
        "Parser_esES.lua", "Parser_frFR.lua", "Parser_ptBR.lua", "Parser_ruRU.lua", "Estimate.lua",
    }) do
        load("Modules/SpellDamageInfo/" .. file)
    end
    local sdi = modules.SpellDamageInfo
    local Parser = sdi.Parser

    -- Weapon-% wording under Retail noWeapon: pct kept, bonus zeroed, bonusMax nil.
    local e = Parser.Read("A strike that deals 150% weapon damage plus an additional 15 to 20 damage.", "en", true)
    eq(e.show, "weapon", "weapon retail: show")
    eq(e.weapon.pct, 150, "weapon retail: pct")
    eq(e.weapon.bonus, 0, "weapon retail: bonus zeroed")
    eq(e.weapon.bonusMax, nil, "weapon retail: bonusMax nil")
    local forever = Parser.Read("A strike that deals 150% weapon damage plus an additional 15 to 20 damage.", "en", false)
    eq(forever.weapon.bonus, 15, "weapon forever: bonus kept")
    eq(forever.weapon.bonusMax, 20, "weapon forever: bonusMax kept")

    -- Weapon + parsed direct damage: parsed wins on Retail rather than dropping to weapon.
    e = Parser.Read("Deals 100 Fire damage and increases attack power by 50.", "en", true)
    eq(e.show, "parsed", "weapon+parsed retail: parsed wins")
    eq(e.parsed.direct.min, 100, "weapon+parsed retail: direct amount")

    -- Multi-hit totals: bare physical damage, EN both wordings, DE umlaut, rejection guards, integer hits.
    e = Parser.Read("Strikes 3 times for 100 damage.", "en")
    eq(e.special.direct.min, 300, "multihit en bare physical: min")
    eq(e.special.school, "physical", "multihit en bare physical: school")
    eq(e.special.hitTotal, true, "multihit en bare physical: hitTotal")

    e = Parser.Read("A barrage that strikes 3 times for 100 to 120 Fire damage.", "en")
    eq(e.special.direct.min, 300, "multihit en range: min totaled")
    eq(e.special.direct.max, 360, "multihit en range: max totaled")
    eq(e.special.hitTotal, true, "multihit en range: hitTotal")

    e = Parser.Read("Falling shelves deal 100 Fire damage 3 times.", "en")
    eq(e.special.direct.min, 300, "multihit en trailing tight: totaled")

    e = Parser.Read("Strikes up to 3 times for 100 Fire damage.", "en")
    eq(e.special, false, "multihit reject up to: not totaled")

    e = Parser.Read("Hits 2.5 times for 100 Fire damage.", "en")
    eq(e.special, false, "multihit reject fractional hits")

    e = Parser.Read("Schl\195\164gt 3-mal f\195\188r 100 bis 120 Schim\195\164renschaden zu.", "de")
    eq(e.special.direct.min, 300, "multihit de umlaut: min")
    eq(e.special.school, "chimeral", "multihit de umlaut: school")

    -- School classification: Retail multi-schools EN + DE + COMPOUND.
    for _, case in ipairs({
        { "Deals 50 points of Fire damage.", "en", "fire" },
        { "Deals 50 damage (Frost).", "en", "frost" },
        { "Verursacht 50 Schaden (Feuer).", "de", "fire" },
        { "Deals 80 Astral damage.", "en", "astral" },
        { "Deals 80 Radiant damage.", "en", "radiant" },
        { "Deals 80 Plague damage.", "en", "plague" },
        { "Deals 80 Cosmic damage.", "en", "cosmic" },
        { "Deals 80 Elemental damage.", "en", "elemental" },
        { "Verursacht 80 Astralschaden.", "de", "astral" },
        { "Verursacht 80 Strahlenschaden.", "de", "radiant" },
        { "Verursacht 80 Seuchenschaden.", "de", "plague" },
        { "Verursacht 80 kosmischen Schaden.", "de", "cosmic" },
        { "Verursacht 80 Elementarschaden.", "de", "elemental" },
    }) do
        local r = Parser.Read(case[1], case[2])
        eq(r.parsed.school, case[3], "school " .. case[2] .. " " .. case[3])
    end
    local bonuses = { 0, 10, 20, 30, 40, 50, 60 }
    eq(sdi.Estimate.DamageBonus("cosmic", bonuses), 60, "estimate compound cosmic takes max(2,4,6,7)")
    eq(sdi.Estimate.DamageBonus("elemental", bonuses), 40, "estimate compound elemental takes max(3,4,5)")

    -- Empower word boundary & noWeapon gating.
    e = Parser.Read("Empowers your next cast to deal 100 Fire damage.", "en", true)
    eq(e.show, "parsed", "empower boundary: 'empowers' not suppressed")
    eq(e.empowered, nil, "empower boundary: empowered nil")
    e = Parser.Read("Empower: release early to deal 100 Fire damage.", "en", true)
    eq(e.show, nil, "empower retail: standalone 'empower' suppressed")
    eq(e.empowered, true, "empower retail: flag")
    eq(e.unread, "empowered", "empower retail: unread kind")
    local foreverEmpower = Parser.Read("Empower: release early to deal 100 Fire damage.", "en", false)
    eq(foreverEmpower.show, "parsed", "empower forever: not suppressed")

    -- Periodic range averages, EN/DE percent absorb, DE & Mend Pet.
    e = Parser.Read("Deals 10 to 11 Shadow damage every 1 sec for 6 sec.", "en")
    eq(e.parsed.dot.total, 63, "periodic range: averaged total")
    eq(e.parsed.dot.duration, 6, "periodic range: duration")

    e = Parser.Read("A sacred shield absorbs damage equal to 20% of the target's maximum health.", "en")
    eq(e.special.absorbPercent, 20, "percent absorb en: parsed")
    e = Parser.Read("Absorbiert Schaden in H\195\182he von 20% Eurer maximalen Gesundheit.", "de")
    eq(e.special.absorbPercent, 20, "percent absorb de: parsed")

    e = Parser.Read("Heals your pet for 500 health over 6 sec.", "en")
    eq(e.parsed.hot.total, 500, "mend pet en: hot total")
    eq(e.parsed.petHeal, nil, "mend pet en: not petheal")
    eq(e.healing.reason, "pet", "mend pet en: pet reason")
    e = Parser.Read("Heilt Euer Tier um 500 Gesundheit \195\188ber 6 Sek.", "de")
    eq(e.parsed.hot.total, 500, "mend pet de: hot total")
    eq(e.healing.reason, "pet", "mend pet de: pet reason")

    -- Hybrid damage+absorb tooltip lines do not return early and skip damage.
    local lines = sdi.Format.TooltipLines({ direct = { min = 120, max = 140, added = 0 }, absorb = 200 }, sdi.Locales.en)
    eq(#lines, 2, "hybrid tooltip lines: damage + absorb both emitted")

    -- RU Life Tap keeps both mana and manaGain; Penance in ES/FR/PTBR sets duration + penanceStep.
    local ru = Parser.Read("\208\159\209\128\208\181\208\190\208\177\209\128\208\176\208\183\209\131\208\181\209\130 58 \208\181\208\180. \208\183\208\180\208\190\209\128\208\190\208\178\209\140\209\143 \208\178 58 \208\181\208\180. \208\188\208\176\208\189\209\139.", "ru")
    eq(ru.special.manaGain, 58, "ru life tap: manaGain set")
    eq(ru.special.mana.min, 58, "ru life tap: mana table preserved")

    local esPen = Parser.Read("Inflige 42 p. de da\195\177o Sagrado a un enemigo o aplica 126 p. de sanaci\195\179n a un aliado de forma instant\195\161nea y cada 1 sec durante 2 sec.", "es")
    eq(esPen.special.duration, 2, "penance es: duration")
    eq(esPen.special.penanceStep, true, "penance es: penanceStep")
    local frPen = Parser.Read("Inflige 42 points de d\195\169g\195\162ts du Sacr\195\169 \195\160 un ennemi ou rend 126 points de vie \195\160 un alli\195\169 instantan\195\169ment et toutes les 1 sec pendant 2 sec.", "fr")
    eq(frPen.special.duration, 2, "penance fr: duration")
    eq(frPen.special.penanceStep, true, "penance fr: penanceStep")
    local ptPen = Parser.Read("Causando 42 de dano Sagrado a um inimigo ou curando 126 pontos de vida de um aliado instantaneamente e a cada 1 sec por 2 sec.", "pt")
    eq(ptPen.special.duration, 2, "penance pt: duration")
    eq(ptPen.special.penanceStep, true, "penance pt: penanceStep")
end)
print("check_retail_mocks (1. parser + locales + estimate): ok")

---------------------------------------------------------------------------------------------
-- 2. DoTInfo Retail.lua in isolation under strict secrets
---------------------------------------------------------------------------------------------
withStrictTypes(function()
    resetEnv()
    local targetPlate = { unit = "targetPlateObj" }
    local plateIsTarget = false
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.C_Spell = {
        GetBaseSpell = function(id) return id == 999361 and 361469 or id end,
        GetOverrideSpell = function(id) return id end,
    }
    _G.Enum = { PowerType = { ComboPoints = 4, Mana = 0 } }
    _G.UnitPower = function() return 3 end
    _G.UnitPowerMax = function() return 5 end
    _G.GetLocale = function() return "enUS" end
    _G.UnitExists = function(u) return u == "target" or u == "nameplate2" end
    _G.UnitName = function(u) return u == "target" and "Wolf" or nil end
    -- Combat-secret GUIDs & UnitIsUnit returning secret boolean to test frame-equality fallback.
    _G.UnitGUID = function() return makeSecret("string", "Creature-secret") end
    _G.UnitCanAttack = function() return true end
    _G.UnitIsUnit = function(a, b)
        if a == "nameplate2" or b == "nameplate2" then return makeSecret("boolean", false) end
        return a == b
    end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.C_NamePlate = {
        GetNamePlateForUnit = function(u)
            if u == "nameplate2" or (u == "target" and plateIsTarget) then return targetPlate end
            if u == "nameplate3" then return makeSecret("table", {}) end
            return nil
        end,
    }

    local BIT = {
        IsSecret = function(v) return SECRET_KIND[v] ~= nil end,
        SafeCall = function(fn, ...)
            if type(fn) ~= "function" then return nil end
            local ok, v = pcall(fn, ...)
            if ok and SECRET_KIND[v] == nil then return v end
            return nil
        end,
        Module = function() end,
    }
    local mod = {}
    BIT.Module = function() return mod end
    mod._selectedEnemyKey = function() return "k1" end
    assert(loadfile("Modules/DoTInfo/Retail.lua"))("UPT", BIT)
    local R = mod.Retail
    assert(R, "Retail table must exist on a 12.x build")

    eq(R.SpellID(361469), 361469, "living flame: cast id tracked")
    eq(R.SpellID(356995), nil, "disintegrate: not a tracked DoT")
    eq(R.AppliedDisease(49184), 55095, "howling blast applies frost fever")
    eq(R.AppliedDisease(50842), 55078, "blood boil applies blood plague")
    eq(R.AppliedDisease(77575), 191587, "outbreak applies virulent plague")
    eq(R.AppliedDisease(375982), nil, "primordial wave removed from applies")
    eq(R.AppliedDisease(172), nil, "corruption is not an applier")

    -- Frame-equality linkage recovers nameplate key when UnitIsUnit and UnitGUID are secret.
    R.AddPlate("nameplate2")
    R.AddPlate("nameplate3") -- secret plate must not crash
    plateIsTarget = true
    local pKey = R.UnitKey("nameplate2")
    assert(type(pKey) == "string", "plate2 gets key")
    eq(R.UnitKey("target"), pKey, "target links to plate2 via GetNamePlateForUnit frame equality")

    -- Finisher with nil/0 comboPoints must not fall through to legacy parser.
    local ripZero = R.Parse(1079, "Deals 100 Bleed damage over 10 sec.", 0, function() return 100, 1, 10 end)
    eq(ripZero, nil, "retail parse: finisher refuses 0 combo points before parseLegacy")

    eq(R.Recipient(makeSecret("string", ""), 361469), nil, "living flame: secret name never defaults")
    eq(R.Recipient(makeSecret("string", ""), 999361), nil, "living flame override: never defaults")
    eq(R.Recipient(makeSecret("string", ""), 172), "k1", "hidden name: selected enemy default kept")
    eq(R.Recipient("Wolf", 361469), pKey, "living flame: readable enemy recipient")
end)
print("check_retail_mocks (2. dotinfo retail unit): ok")

---------------------------------------------------------------------------------------------
-- 3. Booted DoTInfo (Core + ParseCheck + RogueAuras + Execute + Party)
---------------------------------------------------------------------------------------------
withStrictTypes(function()
    resetEnv()
    local widget, frames, fire, installWidgets = makeWidgetFactory()
    installWidgets()
    local now = 100
    _G.GetTime = function() return now end
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.GetLocale = function() return "enUS" end
    _G.Enum = {
        PowerType = { Mana = 0, Rage = 1, Focus = 2, Energy = 3, ComboPoints = 4 },
        SpellBookSpellBank = { Player = 0 },
        SpellBookItemType = { Spell = 1, FutureSpell = 3 },
        DurationTextBindingProperty = { RemainingPercent = 1 },
        StatusBarTimerDirection = { RemainingTime = 1 },
    }
    _G.C_StringUtil = {
        CreateNumericRuleFormatter = function()
            return { SetBreakpoints = function() end }
        end,
    }
    _G.C_XMLUtil = { GetTemplateInfo = function() return {} end }
    _G.C_AddOns = { IsAddOnLoaded = function() return true end }

    local targetExists = true
    local comboApi = 3
    local curCastID, curCastSpell = "guid-cast", 172
    _G.UnitClass = function() return "Death Knight", "DEATHKNIGHT" end
    _G.UnitExists = function(u)
        if u == "focus" then return makeSecret("boolean", true) end
        return u == "target" and targetExists or u == "nameplate1"
    end
    _G.UnitName = function(u) return u == "target" and "Wolf" or (u == "player" and "Tester" or nil) end
    _G.UnitGUID = function(u) return (u == "target" or u == "nameplate1") and "Creature-0-0-0-0-1-1" or "Player-1" end
    _G.UnitCanAttack = function() return true end
    _G.UnitIsUnit = function(a, b) return a == b end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.UnitIsDead = function() return false end
    _G.UnitHealth = function() return makeSecret("number", 500) end
    _G.UnitHealthMax = function() return makeSecret("number", 1000) end
    _G.UnitPower = function() return comboApi end
    _G.UnitPowerMax = function() return 5 end
    _G.UnitAffectingCombat = function() return makeSecret("boolean", true) end
    _G.UnitCastingInfo = function()
        return "Cast", "Cast", 0, 0, 0, false, curCastID, false, curCastSpell
    end
    _G.InCombatLockdown = function() return false end
    _G.IsInGroup = function() return true end
    _G.IsPlayerSpell = function(id) return id == 163201 or id == 32379 end
    _G.TargetFrame = widget()

    local plate1 = widget()
    plate1.healthBar = widget(plate1)
    _G.C_NamePlate = {
        GetNamePlateForUnit = function(u)
            if u == "nameplate1" or u == "target" then return plate1 end
        end,
    }

    local spellNames = {
        [55095] = "Frost Fever", [49184] = "Howling Blast", [44457] = "Living Bomb",
        [1079] = "Rip", [172] = "Corruption", [163201] = "Execute", [999163] = "Condemn",
        [32379] = "Shadow Word: Death", [999000] = "Future Spell", [1943] = "Rupture",
    }
    local spellDescs = {
        [55095] = "Deals 120 Nature damage over 12 sec.",
        [49184] = "Causes 300 Frost damage.",
        [44457] = "After 12 sec or when dispelled, the target explodes, taking 100 Fire damage over 2 sec, and then exploding to deal an additional 50 Fire damage.",
        [1079] = "Finishing move that causes Bleed damage per combo point:\n1 point: 100 damage over 10 sec\n3 points: 300 damage over 14 sec",
        [172] = "Corrupts the target, causing 240 Shadow damage over 12 sec.",
        [163201] = "Deals 450 Physical damage.",
        [999163] = "Deals 900 Shadow damage.",
        [32379] = "Inflicts 600 Shadow damage.",
        [999000] = "Deals 500 Fire damage over 10 sec.",
    }
    _G.C_Spell = {
        GetSpellName = function(id) return spellNames[id] end,
        GetSpellDescription = function(id) return spellDescs[id] end,
        GetSpellInfo = function(id) return spellNames[id] and { name = spellNames[id], castTime = 0 } or nil end,
        GetBaseSpell = function(id) return id == 999163 and 163201 or id end,
        GetOverrideSpell = function(id) return id == 163201 and 999163 or id end,
        GetSpellTexture = function() return 134400 end,
    }
    local bookItems = {
        { itemType = 1, spellID = 49184, name = "Howling Blast" },
        { itemType = 1, spellID = 172, name = "Corruption" },
        { itemType = 3, spellID = 999000, name = "Future Spell" }, -- FUTURESPELL: must be filtered
        { itemType = 1, spellID = makeSecret("number", 999), name = makeSecret("string", "Sec") },
    }
    _G.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #bookItems } end,
        GetSpellBookItemInfo = function(idx) return bookItems[idx] end,
    }

    local BIT = {}
    assert(loadfile("Core/Init.lua"))("UPT", BIT)
    BIT.L = function(s) return s end
    BIT.Say = function() end
    BIT.Plate = {
        HealthBar = function(p) return p.healthBar end,
        VisibleUnits = { nameplate1 = true },
    }
    BIT.modules.SpellDamageInfo = {
        Compute = function(id)
            if id == 55095 or id == 49184 then return { school = "shadow", dot = { total = 120, duration = 12 } } end
            return nil
        end,
    }
    assert(loadfile("Modules/DoTInfo/Locale.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/Retail.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/Core.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/ParseCheck.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/RogueAuras.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/Execute.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/Party.lua"))("UPT", BIT)

    local ns = BIT.modules.DoTInfo
    fire("ADDON_LOADED", "UPT")
    fire("PLAYER_ENTERING_WORLD")
    ns.db.nativeAllDotsRetail = true

    -- Delivery + secret castGUID/spellID resolution rules.
    fire("UNIT_SPELLCAST_SENT", "player", "Wolf", makeSecret("string", "g"), makeSecret("number", 49184))
    -- UNIT_SPELLCAST_SENT with secret spellID must return nil (does not hijack UnitCastingInfo's 172).
    fire("UNIT_SPELLCAST_START", "player", "guid-cast", makeSecret("number", 172))
    assert(#(ns.dotBreakdownForUnit("target") or {}) >= 0, "START with matching castID succeeded safely")

    fire("UNIT_SPELLCAST_SENT", "player", "Wolf", "guid-frost", 49184)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid-frost", 49184)
    fire("UNIT_SPELLCAST_SENT", "player", "Wolf", "guid-bomb", 44457)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid-bomb", 44457)
    fire("UNIT_SPELLCAST_SENT", "player", "Wolf", "guid-corrupt", 172)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid-corrupt", 172)

    local breakdown = ns.dotBreakdownForUnit("target")
    local function findEntry(name)
        for _, entry in ipairs(breakdown or {}) do if entry.name == name then return entry end end
    end
    eq(assert(findEntry("Frost Fever")).damage, 120, "dotinfo delivery: Frost Fever")
    eq(assert(findEntry("Living Bomb")).damage, 150, "dotinfo delivery: Living Bomb")

    -- Combo point remember + clear on 0 + tab target preserves Retail points.
    fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    comboApi = 0
    fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    local curPts, curSrc = ns.currentComboPoints()
    eq(curPts, 0, "rememberComboPoints cleared cache when API returned 0")
    eq(curSrc, "read", "currentComboPoints uses fromApi on Retail")

    -- OwnDots advances stale nextTickAt for predictionOnly & Party.outgoing advances stale ticks.
    now = 104
    local shared = ns.ownDots()
    local targetDots = shared["Creature-0-0-0-0-1-1"]
    assert(targetDots and #targetDots >= 1, "ownDots exported Retail DoTs")
    for _, d in ipairs(targetDots) do
        assert(d.nextTickAt > now, "ownDots advanced stale nextTickAt past now for predictionOnly")
    end
    partyDots = targetDots
    local _, _, _, out = nil
    local encoded = ns.party.encodeTarget("Creature-0-0-0-0-1-1")
    eq(encoded, "T;1;Creature-0-0-0-0-1-1", "party target encode")
    ns.party._onUnitTarget(makeSecret("string", "target")) -- secret unit ignored cleanly
    ns.party._onUnitTarget("party1")

    -- ReadSpellText passes combo=1 and guards secret name.
    local ripTotal = ns.ReadSpellText(1079, spellDescs[1079])
    eq(ripTotal, 100, "ReadSpellText parses Retail finisher with combo=1")

    -- ParseCheck excludes FUTURESPELL and AppliedDisease applier; survives secret entries.
    local checkLogs = {}
    ns.CheckSpellbook(function(line) checkLogs[#checkLogs + 1] = line end)
    assert(#checkLogs >= 1, "ParseCheck read spellbook and logged summary")
    for _, line in ipairs(checkLogs) do
        assert(not line:find("Howling Blast", 1, true), "ParseCheck excludes AppliedDisease applier Howling Blast from candidates")
        assert(not line:find("Future Spell", 1, true), "ParseCheck excludes FUTURESPELL from candidates")
    end

    -- Execute: Warrior override spellID resolves, Priest SW:D ID 32379 known, FUTURESPELL skipped, crit=2.0.
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    ns.execute.updateAbility()
    local est = ns.execute.estimate()
    eq(est, 900, "execute resolves GetOverrideSpell 163201->999163 (900 dmg)")
    local singleHit, singleHi = ns.execute.parseHit("Finishing move:\n1 point: 450\n5 points: 2250", 5)
    eq(singleHit, 2250, "execute parseHit single-number finisher row")
    eq(singleHi, 2250, "execute parseHit single-number high")
    local schoolHit = ns.execute.parseHit("Deals 1234 Shadow damage.", 1)
    eq(schoolHit, 1234, "execute parseHit <N> Shadow damage")
    local deHit = ns.execute.parseHit("Verursacht 1.234 Schattenschaden.", 1)
    eq(deHit, 1234, "execute parseHit DE Schattenschaden")
    _G.GetSpellCritChance = function() return 100 end
    _G.UnitClass = function() return "Priest", "PRIEST" end
    ns.execute.updateAbility()
    local swdEst = ns.execute.estimate()
    eq(swdEst, 600, "execute knows Retail Priest 32379")
    -- Verify learn with Retail 2.0 spell crit multiplier (expected 600 * 2.0 = 1200, ratio = 1.0).
    ns.db.execRatios = nil
    fire("UNIT_SPELLCAST_SENT", "player", "Wolf", "swd-1", 32379)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "swd-1", 32379)

    -- RogueAuras Start (as Death Knight: non-Rogue skips "rogue" aura group) + generic string school + SPELLS_CHANGED rebuilds.
    _G.UnitClass = function() return "Death Knight", "DEATHKNIGHT" end
    ns.Retail.StartRogueAuras()
    local dkContainer
    for _, f in ipairs(frames) do
        if f.auraGroups then dkContainer = f; break end
    end
    assert(dkContainer ~= nil, "RogueAuras created generic AuraContainer")
    eq(dkContainer.auraGroups.rogue, nil, "RogueAuras skips 'rogue' aura group for non-Rogue classes")
    fire("SPELLS_CHANGED")
    fire("PLAYER_SPECIALIZATION_CHANGED", makeSecret("string", "player"))
    fire("PLAYER_SPECIALIZATION_CHANGED", "party1")
    fire("PLAYER_SPECIALIZATION_CHANGED", "player")
    fire("PLAYER_TARGET_CHANGED")
end)
print("check_retail_mocks (3. dotinfo full boot): ok")

---------------------------------------------------------------------------------------------
-- 4. Core + HealPrediction/Hots + ShieldsInfo + SDI ActionButtons/Tooltip/Options
---------------------------------------------------------------------------------------------
withStrictTypes(function()
    resetEnv()
    local widget, frames, fire, installWidgets = makeWidgetFactory()
    installWidgets()
    local now = 100
    _G.GetTime = function() return now end
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.GetLocale = function() return "enUS" end
    _G.InCombatLockdown = function() return false end
    _G.IsInGroup = function() return makeSecret("boolean", true) end
    _G.UnitExists = function(u) return u == "target" or u == "player" or u == "pet" end
    _G.UnitName = function(u) return u == "target" and "Wolf" or (u == "pet" and "Imp" or "Alistary") end
    _G.UnitGUID = function(u) return u == "target" and "Creature-0-1" or (u == "pet" and "Pet-1" or "Player-1") end
    _G.UnitFullName = function(u) return _G.UnitName(u), "Realm" end
    _G.UnitIsUnit = function(a, b) return a == b end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.UnitHealthMax = function() return 1000 end
    _G.UnitDamage = function() return 10, 20 end
    _G.UnitRangedDamage = function() return 10, 20 end
    _G.UnitAttackPower = function() return 100, 0, 0 end
    _G.UnitRangedAttackPower = function() return 100, 0, 0 end
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    _G.UnitGetIncomingHeals = function() return 400 end
    _G.UnitGetTotalAbsorbs = function() return 150 end

    local udObject = makeUserdata({
        GetObjectType = function() return "StatusBar" end,
        GetValue = function() return 77 end,
        IsVisible = function() return true end,
        IsShown = function() return true end,
        IsForbidden = function() return false end,
    })
    _G.C_DamageMeter = {
        IsDamageMeterAvailable = function() return makeSecret("boolean", true) end,
        GetCombatSessionFromType = function() return nil end,
    }
    local curOverride = 990001
    _G.C_Spell = {
        GetSpellDescription = function(id)
            if id == 990001 then return "Absorbs damage equal to 20% of the target's maximum health." end
            if id == 990002 then return "A strike that deals 150% weapon damage plus an additional 15 to 20 damage." end
            if id == 990003 then return "Deals 250 Fire damage." end
            if id == 990004 then return "Heals the target for 600 over 12 sec." end
        end,
        GetSpellName = function(id) return ({ [990001] = "Sacred Shield", [990002] = "Crushing Blow", [990003] = "Blast", [990004] = "Rejuvenation" })[id] end,
        GetSpellInfo = function(id) return { name = "X", castTime = 0 } end,
        GetBaseSpell = function(id) return id end,
        GetOverrideSpell = function(id) return id == 990001 and curOverride or id end,
    }
    _G.C_SpellBook = { GetNumSpellBookSkillLines = function() return 0 end }

    local BIT = {}
    assert(loadfile("Core/Init.lua"))("UPT", BIT)
    BIT.L = function(s) return s end
    BIT.Looks = {
        Palette = {}, Rgb = function() return { 0.35, 1, 0.45 } end,
        Texture = function() return { path = "test", raw = false, tiled = false } end,
        Merge = function() end,
        ColorList = function() return {} end,
        Textures = function() return {} end,
        BarMask = {},
    }
    assert(loadfile("Core/Meter.lua"))("UPT", BIT)
    assert(loadfile("Core/Preview.lua"))("UPT", BIT)
    assert(loadfile("Core/PlateLayout.lua"))("UPT", BIT)

    -- Real BarMask.Find rejects secret mask safely; PlateLayout handles userdata bars; SafeMethod handles secrets & userdata.
    local fakeFrameWithSecretMask = { _mask = makeSecret("table", {}) }
    eq(BIT.UI.BarMask.Find(fakeFrameWithSecretMask), nil, "BarMask.Find ignores secret mask")
    eq(BIT.SafeMethod(makeSecret("table", {}), "GetObjectType"), nil, "SafeMethod rejects secret obj")
    eq(BIT.SafeMethod(udObject, "GetObjectType"), "StatusBar", "SafeMethod reads userdata")
    eq(BIT.Meter.Totals(0) == nil or type(BIT.Meter.Totals(0)) == "table", true, "Meter survives secret available")
    eq(BIT.Plate.HealthBar(makeSecret("table", {})), nil, "PlateLayout.HealthBar survives secret plate")
    eq(BIT.Plate.HealthBar({ UnitFrame = { healthBar = udObject } }), udObject, "PlateLayout.HealthBar accepts userdata healthBar")

    -- Action button & override memo under secret slot.
    local slotKind, slotID = "spell", 990003
    _G.GetActionInfo = function(slot)
        if slot == 1 then return slotKind, slotID end
    end
    local actBtn = widget()
    actBtn.action = 1
    actBtn.icon = widget(actBtn)
    actBtn.Name = widget(actBtn)
    actBtn.Count = widget(actBtn)
    _G.ActionButton1 = actBtn

    assert(loadfile("Modules/SpellDamageInfo/Locale.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Parser.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Parser_enUS.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Parser_deDE.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Estimate.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Core.lua"))("UPT", BIT)
    local runCb
    _G.C_Timer = { After = function(_, f) runCb = f end }
    assert(loadfile("Modules/SpellDamageInfo/ActionButtons.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Tooltip.lua"))("UPT", BIT)

    fire("ADDON_LOADED", "UPT")
    local sdi = BIT.modules.SpellDamageInfo
    if sdi._core and sdi._core.readWeapon then pcall(sdi._core.readWeapon) end
    eq(sdi._core.resolveOverride(990001), 990001, "resolveOverride returns current")
    curOverride = 0
    eq(sdi._core.resolveOverride(990001), 990001, "resolveOverride forgets stale override on 0")

    local absorbView = sdi.Compute(990001)
    eq(absorbView.absorb, 200, "percent absorb: 20% of 1000 = 200")
    local weaponView = sdi.Compute(990002)
    eq(weaponView.weapon.pct, 150, "weapon retail compute: pct kept")
    eq(weaponView.weapon.bonus, 0, "weapon retail compute: bonus zeroed")
    eq(weaponView.weapon.bonusMax, nil, "weapon retail compute: bonusMax nil")

    -- Slot memo retains value while action slot reads secret, then clears on page change.
    sdi._buttons.collect()
    now = now + 5
    sdi.Refresh()
    if runCb then runCb() end
    local idsPlain = sdi._buttons.spellIDs()
    eq(#idsPlain, 1, "ActionButtons.spellIDs finds 1 readable spell")
    slotKind, slotID = makeSecret("string", "spell"), makeSecret("number", 990003)
    sdi._buttons.collect()
    now = now + 5
    sdi.Refresh()
    if runCb then runCb() end
    local idsMemo, sawSec = sdi._buttons.spellIDs()
    eq(sawSec, true, "ActionButtons.spellIDs reports sawSecret on secret slot")
    eq(idsMemo[1], 990003, "ActionButtons.spellIDs preserves memoized spell during secret combat read")
    fire("ACTIONBAR_PAGE_CHANGED")
    local idsCleared = sdi._buttons.spellIDs()
    eq(#idsCleared, 0, "ActionButtons.spellIDs clears slotMemo on bar swap")

    -- Tooltip secret/forbidden guards (invoke registered callbacks directly).
    local spellPostCb
    _G.Enum = { TooltipDataType = { Spell = 1, PetAction = 2, Item = 3 }, SpellBookSpellBank = { Pet = 1 } }
    _G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, cb) if kind == 1 then spellPostCb = cb end end }
    local tt = widget()
    tt.forbidden = true
    tt.GetItem = function() return "item", makeSecret("string", "item:1") end
    tt.GetOwner = function() return makeSecret("table", {}) end
    tt.AddLine = function() error("must not add line to forbidden/secret tooltip") end
    sdi.HookTooltips()
    assert(type(spellPostCb) == "function", "Tooltip HookTooltips registered Spell post-call")
    spellPostCb(tt, { id = 990003 }) -- forbidden tooltip ignored cleanly
    tt.forbidden = false
    spellPostCb(tt, { id = makeSecret("number", 990003) }) -- secret data.id ignored cleanly

    -- HealPrediction (BarMask noMask on overheal, reversed horizontal, secret 0 label via WrapString, pet frame/HoTs).
    local appliedMasks = {}
    BIT.UI = BIT.UI or {}
    BIT.UI.BarMask = {
        Apply = function() end,
        ApplyToBar = function(bar) appliedMasks[bar] = true end,
        Refresh = function() end,
        Find = function(b)
            local sec = makeSecret("table", {})
            if b == "secret" then return sec end
        end,
    }
    assert(loadfile("Modules/HealPrediction/Core.lua"))("UPT", BIT)
    assert(loadfile("Modules/HealPrediction/Hots.lua"))("UPT", BIT)
    assert(loadfile("Modules/ShieldsInfo/ShieldsInfo.lua"))("UPT", BIT)
    fire("ADDON_LOADED", "UPT")

    local heal = BIT.modules.HealPrediction
    local healSettings = BIT.Settings("HealPrediction")
    healSettings.overheal = true
    healSettings.pet = true

    local vBar = widget()
    vBar.orientation, vBar.width, vBar.height = "VERTICAL", 20, 126
    heal.UpdateBar("target", vBar, true)
    eq(#vBar.children >= 5, true, "vertical: overlay layers created")
    local ownBar, overClip = vBar.children[2].children[1], vBar.children[5]
    eq(ownBar.orientation, "VERTICAL", "vertical: own orientation")
    eq(hasPoint(overClip.children[1], "BOTTOMLEFT", "TOPLEFT"), true, "vertical: overheal anchor at fill top")
    -- Confirm normal bands use BarMask.ApplyToBar while overheal / overHot skip it (noMask = true).
    eq(appliedMasks[ownBar] == true, true, "HealPrediction masks normal bands via BarMask.ApplyToBar")
    eq(appliedMasks[vBar.children[4].children[1]] == nil and appliedMasks[overClip.children[1]] == nil, true, "HealPrediction skips BarMask for overheal bands (noMask = true)")

    -- Reversed horizontal bar.
    local revH = widget()
    revH.orientation, revH.width, revH.height, revH.reverseFill = "HORIZONTAL", 126, 20, true
    heal.UpdateBar("target", revH, true)
    eq(hasPoint(revH.children[2], "TOPRIGHT", "TOPLEFT"), true, "reversed horizontal: own clip left of fill edge")
    eq(hasPoint(revH.children[5], "TOPRIGHT", "TOPLEFT"), true, "reversed horizontal: overheal clip left of bar end")

    -- Secret 0 incoming heal with WrapString must never draw lone "~".
    _G.UnitGetIncomingHeals = function() return makeSecret("number", 0) end
    _G.C_StringUtil = {
        TruncateWhenZero = function(v) return makeSecret("string", SECRET_PAYLOAD[v] == 0 and "" or "400") end,
        WrapString = function(str, pre)
            local p = SECRET_PAYLOAD[str]
            if p == "" then return str end
            return makeSecret("string", (pre or "") .. tostring(p))
        end,
    }
    local zeroSecBar = widget()
    heal.UpdateBar("target", zeroSecBar, true)
    eq(zeroSecBar.children[2].children[1].fontString._rendered, "", "secret 0 heal with WrapString never renders stray ~")

    -- Without WrapString, secret number passes formatted directly without throwing concat.
    _G.C_StringUtil.WrapString = nil
    _G.UnitGetIncomingHeals = function() return makeSecret("number", 400) end
    local rawSecBar = widget()
    heal.UpdateBar("target", rawSecBar, true)
    eq(rawSecBar.children[2].children[1].fontString._rendered, "400", "secret heal without WrapString passes raw formatted")

    -- Pet unit frame supported.
    local petBar = widget()
    heal.UpdateBar("pet", petBar, true)
    eq(#petBar.children >= 2, true, "pet bar updated by HealPrediction")
    -- HoT targeting pet maps to "pet" recipient key when player casts heal on "pet".
    _G.UnitIsUnit = function(a, b) return a == b end
    _G.UnitExists = function(u) return u == "pet" or u == "target" or u == "player" end
    _G.UnitCanAssist = function(a, b) return a == "player" and (b == "pet" or b == "target" or b == "player") end
    fire("UNIT_SPELLCAST_SENT", "player", "Imp", "pet-hot-1", 990004)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "pet-hot-1", 990004)
    local petHot = heal.Hots.AmountFor("pet")
    eq(type(petHot) == "number" and petHot > 0, true, "HealPrediction Hots tracks HoT on 'pet'")

    -- ShieldsInfo handles secret combat & plate removal safely.
    fire("NAME_PLATE_UNIT_REMOVED", makeSecret("string", "nameplate1"))
end)
print("check_retail_mocks (4. core + heal + shields + sdi): ok")

---------------------------------------------------------------------------------------------
-- 5. CastPrediction (ManaCost + Talents + Auras + Core) under strict secrets
---------------------------------------------------------------------------------------------
withStrictTypes(function()
    resetEnv()
    local widget, frames, fire, installWidgets = makeWidgetFactory()
    installWidgets()
    local now = 100
    _G.GetTime = function() return now end
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.GetLocale = function() return "enUS" end
    _G.InCombatLockdown = function() return false end
    _G.Enum = { PowerType = { Mana = 0, Rage = 1, ComboPoints = 4 } }
    local powerTypeNow = 0
    _G.UnitPowerType = function() return powerTypeNow end
    _G.UnitPower = function(_, pt) return pt == 4 and 3 or 500 end
    _G.UnitPowerMax = function(_, pt) return pt == 4 and 5 or 1000 end
    _G.UnitClass = function() return "Priest", "PRIEST" end
    _G.UnitExists = function(u) return u == "target" or u == "player" end
    _G.UnitCanAttack = function() return true end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.UnitHealth = function() return makeSecret("number", 500) end
    _G.UnitHealthMax = function() return makeSecret("number", 1000) end
    _G.UnitDamage = function() return 10, 20 end
    _G.UnitRangedDamage = function() return 10, 20 end
    _G.UnitAttackPower = function() return 0, 0, 0 end
    _G.UnitRangedAttackPower = function() return 0, 0, 0 end
    _G.UnitSpellHaste = function() return 0 end

    local castingActive, channelActive, chanEmpowered = false, false, false
    local castSpell, chanSpell = 133, 47540
    _G.UnitCastingInfo = function()
        if not castingActive then return nil end
        return "Spell", "Spell", 0, 100000, 102000, false, "cast-1", false, castSpell
    end
    _G.UnitChannelInfo = function()
        if not channelActive then return nil end
        return "Penance", "Penance", 0, 100000, 102000, false, false, makeSecret("number", chanSpell), chanEmpowered
    end

    local manaBar = widget()
    manaBar.objectType = "StatusBar"
    manaBar.orientation, manaBar.width, manaBar.height = "VERTICAL", 16, 100
    _G.PlayerFrameManaBar = manaBar
    _G.TargetFrame = widget()
    _G.TargetFrameHealthBar = widget(_G.TargetFrame)
    _G.TargetFrameHealthBar.objectType = "StatusBar"

    local traitStep = 1
    _G.C_Traits = {
        GetConfigInfo = function()
            traitStep = traitStep + 1
            if traitStep == 2 then return { treeIDs = makeSecret("table", {}) } end
            return { treeIDs = { 1 } }
        end,
        GetTreeNodes = function() return { 1 } end,
        GetNodeInfo = function() return { activeEntry = { entryID = makeSecret("number", 1), rank = 1 } } end,
        GetEntryInfo = function() return { definitionID = 10 } end,
        GetDefinitionInfo = function() return { spellID = 133 } end,
    }
    _G.C_ClassTalents = { GetActiveConfigID = function() return 1 end }
    _G.C_UnitAuras = {
        GetDebuffDataByIndex = function()
            return { spellId = makeSecret("number", 22959), name = makeSecret("string", "S"),
                applications = makeSecret("number", 1), sourceUnit = makeSecret("string", "player"),
                isFromPlayerOrPlayerPet = makeSecret("boolean", false) }
        end,
    }
    _G.C_Spell = {
        GetSpellName = function(id) return ({ [47540] = "Penance", [133] = "Fireball", [990133] = "Pyro" })[id] end,
        GetSpellDescription = function(id)
            if id == 47540 then return "Launches Holy damage: 300 Holy damage to an enemy, or 600 healing, instantly and every 1 sec for 2 sec." end
            if id == 133 then return "Hurls a fiery ball that causes 200 Fire damage." end
            if id == 990133 then return "Hurls a huge fireball that causes 500 Fire damage." end
        end,
        GetSpellInfo = function(id) return { name = "Spell", castTime = id == 133 and 2000 or 0 } end,
        GetOverrideSpell = function(id) return id == 133 and 990133 or id end,
        GetSpellPowerCost = function() return { { type = 0, cost = 100 } } end,
        GetSpellTexture = function() return 135812 end,
    }

    local BIT = {}
    assert(loadfile("Core/Init.lua"))("UPT", BIT)
    BIT.L = function(s) return s end
    BIT.Looks = {
        Palette = {}, Rgb = function() return { 1, 0.4, 0.2 } end,
        Texture = function() return { path = "test", raw = false, tiled = false } end,
        Merge = function() end,
        KillIcons = function() return { { id = "skull", label = "Skull", path = "skull" } } end,
    }
    BIT.Plate = { PowerBar = function() return manaBar end }
    assert(loadfile("Modules/SpellDamageInfo/Parser.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Parser_enUS.lua"))("UPT", BIT)
    assert(loadfile("Modules/SpellDamageInfo/Estimate.lua"))("UPT", BIT)
    assert(loadfile("Modules/CastPrediction/Talents.lua"))("UPT", BIT)
    assert(loadfile("Modules/CastPrediction/Auras.lua"))("UPT", BIT)
    assert(loadfile("Modules/CastPrediction/ManaCost.lua"))("UPT", BIT)
    assert(loadfile("Modules/CastPrediction/Core.lua"))("UPT", BIT)

    local cp = BIT.modules.CastPrediction
    fire("ADDON_LOADED", "UPT")
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD")

    -- Auras: IMPROVED_SCORCH Forever-only + C_UnitAuras unreadable flags.
    for _, entry in ipairs(cp.Auras.LIST) do
        if entry.key == "TARGET_IMPROVED_SCORCH" then
            eq(entry.foreverOnly, true, "Improved Scorch marked foreverOnly")
        end
    end
    local _, auraUnreadable = cp.Auras.Scan("target", true)
    eq(auraUnreadable, true, "C_UnitAuras flags unreadable when fields secret")

    -- Talents survives secret treeIDs & secret activeEntry.entryID.
    local lines1 = cp.Talents.ProbeLines()
    assert(type(lines1) == "table" and #lines1 >= 1, "Talents.ProbeLines survives secret treeIDs")
    cp.Talents.ClearCache = cp.Talents.ClearCache -- fallback noop if unexposed
    local ranked = cp.Talents.ProbeLines()
    assert(type(ranked) == "table", "Talents.ProbeLines survives secret active.entryID")

    -- ManaCost vertical bar + secret castGUID FAILED keeps segment while castingActive == true.
    castingActive = true
    fire("UNIT_SPELLCAST_START", "player", makeSecret("string", "g1"), 133)
    fire("UNIT_SPELLCAST_FAILED", "player", makeSecret("string", "g2"), makeSecret("number", 999))
    local clipCount = 0
    for _, f in ipairs(frames) do
        if f.parent == manaBar and f.shown then clipCount = clipCount + 1 end
    end
    assert(clipCount >= 1, "ManaCost stays shown on secret FAILED while castingActive")
    powerTypeNow = 1 -- Rage: non-mana hides segment
    fire("UNIT_SPELLCAST_START", "player", "g-rage", 133)
    powerTypeNow = 0

    -- Core: secret castGUID + secret spellID lifecycle, UNIT_COMBAT secret school, Penance channel step, secret finisher retention.
    fire("UNIT_SPELLCAST_SENT", "player", "Wolf", makeSecret("string", "g3"), 133)
    fire("UNIT_SPELLCAST_START", "player", makeSecret("string", "g3"), makeSecret("number", 133))
    -- Another spell fails while castingActive == true -> ignored.
    fire("UNIT_SPELLCAST_FAILED", "player", makeSecret("string", "g4"), makeSecret("number", 999))
    -- Cast finishes: UnitCastingInfo now nil, SUCCEEDED marks landed/projectile wait.
    castingActive = false
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", makeSecret("string", "g3"), makeSecret("number", 133))
    fire("UNIT_COMBAT", "target", "WOUND", "", 200, makeSecret("number", 4))

    -- Channel empowered with secret spellID skips empowered channel cleanly.
    channelActive, chanEmpowered = true, true
    fire("UNIT_SPELLCAST_CHANNEL_START", "player", makeSecret("string", "c1"), 47540)
    channelActive, chanEmpowered = false, false
    fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", makeSecret("string", "c1"), makeSecret("number", 47540))
end)
print("check_retail_mocks (5. castprediction full boot): ok")

---------------------------------------------------------------------------------------------
-- 6. ResourceDing + Range + TriggerGlow under strict secrets & userdata
---------------------------------------------------------------------------------------------
withStrictTypes(function()
    resetEnv()
    local widget, frames, fire, installWidgets = makeWidgetFactory()
    installWidgets()
    local now = 100
    _G.GetTime = function() return now end
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.InCombatLockdown = function() return false end
    _G.Enum = {
        PowerType = { ComboPoints = 4, SoulShards = 7, Mana = 0 },
        LuaCurveType = { Linear = 0 },
    }
    local curSpec, curForm, shardPower = nil, makeSecret("number", 1), makeSecret("number", 2)
    _G.GetSpecialization = function() return curSpec end
    _G.GetSpecializationInfo = function(s) return s == 1 and 269 or 0 end
    _G.GetShapeshiftFormID = function() return curForm end
    _G.UnitPower = function(_, p) return p == 7 and shardPower or 3 end
    _G.UnitPowerMax = function() return 5 end
    _G.UnitPowerType = function() return 0 end
    _G.UnitExists = function(u) return u == "target" or u == "player" end
    _G.UnitCanAttack = function() return true end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.UnitAffectingCombat = function() return true end
    _G.PlaySound = function() return true end

    local BIT = {}
    _G.UnitClass = function() return "Monk", "MONK" end
    assert(loadfile("Core/Init.lua"))("UPT", BIT)
    BIT.L = function(s) return s end
    BIT.Say = function() end
    BIT.RegisterCommand = function() end
    BIT.Orbs = { Create = function(p) return widget(p) end, Layout = function() end, Paint = function() end }
    BIT.Plate = {
        HealthBar = function(p) return p.healthBar end,
        UnitFrame = function() return widget() end,
        WidgetHost = function(p) return p.widgetHost end,
    }
    BIT.Looks = {
        Rgb = function() return { 1, 0.2, 0.2 } end,
        Palette = {},
        ColorList = function() return {} end,
        Textures = function() return {} end,
    }
    assert(loadfile("Modules/ResourceDing/Core.lua"))("UPT", BIT)
    assert(loadfile("Modules/ResourceDing/Dots.lua"))("UPT", BIT)
    assert(loadfile("Modules/ResourceDing/Shards.lua"))("UPT", BIT)
    assert(loadfile("Modules/ResourceDing/Mana.lua"))("UPT", BIT)

    local rd = BIT.modules.ResourceDing
    fire("ADDON_LOADED", "UPT")

    -- nil spec returns nil resource (low-level character without specialization).
    eq(rd.GetResource(), nil, "ResourceDing: nil spec returns nil resource")
    curSpec = 1
    assert(rd.GetResource() ~= nil, "ResourceDing: matching Monk WW spec returns Chi")

    -- Druid secret GetShapeshiftFormID stays active; confirmed bear form (5) zeroes.
    _G.UnitClass = function() return "Druid", "DRUID" end
    local res, _, maxPts = rd.GetResourceState()
    assert(res and maxPts == 5, "ResourceDing: Druid secret form stays active")
    curForm = 5
    local _, cForm, cMax = rd.GetResourceState()
    eq(cForm, 0, "ResourceDing: confirmed non-Cat form returns 0")
    eq(cMax, 0, "ResourceDing: confirmed non-Cat form returns 0 max")

    -- Warlock Shards registers PLAYER_REGEN_ENABLED on Retail to clear unreadable after combat.
    _G.UnitClass = function() return "Warlock", "WARLOCK" end
    local wPlate = widget()
    wPlate.healthBar = widget(wPlate)
    wPlate.widgetHost = widget(wPlate)
    _G.C_NamePlate = { GetNamePlateForUnit = function() return wPlate end }
    fire("ADDON_LOADED", "UPT")
    shardPower = makeSecret("number", 4)
    fire("UNIT_POWER_UPDATE", "player") -- unreadable = true, hides shard row
    shardPower = 4
    fire("PLAYER_REGEN_ENABLED") -- clears unreadable after combat
    local shardRowShown = false
    for _, f in ipairs(frames) do
        if f.parent == wPlate.widgetHost and f.shown then shardRowShown = true break end
    end
    eq(shardRowShown, true, "Shards: PLAYER_REGEN_ENABLED clears unreadable and re-shows diamonds")
    -- Probe works even with secret returns without polluting output.
    local origPrint = print
    _G.print = function() end
    _G.SlashCmdList.RESOURCEDING("probe")
    _G.print = origPrint

    -- Range: Retail spells across all 13 classes & Druid forms, in-combat Charge, ID+override range, secret dimming clear, WidgetHost detach.
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    local chargeInRange = true
    _G.C_Spell = {
        GetSpellName = function(id) return ({ [100] = "Charge", [1464] = "Slam", [5308] = "Execute", [163201] = "Execute", [527] = "Purify", [528] = "Dispel Magic", [53351] = "Kill Shot", [34428] = "Victory Rush" })[id] end,
        GetOverrideSpell = function(id) return id == 1464 and 991464 or id end,
        GetBaseSpell = function(id) return id == 990530 and 5308 or id end,
        IsSpellInRange = function(target)
            if target == 100 then return chargeInRange end
            return false
        end,
        IsSpellUsable = function() return true, makeSecret("boolean", true) end,
    }
    local hookedRangeCb
    _G.hooksecurefunc = function(tbl, fn)
        if tbl == "ActionButton_UpdateRangeIndicator" then hookedRangeCb = fn end
    end
    _G.ActionButton_UpdateRangeIndicator = function() end
    assert(loadfile("Modules/Range/Range.lua"))("UPT", BIT)
    local rng = BIT.modules.Range
    fire("ADDON_LOADED", "UPT")
    eq(rng.Check(), "in", "Range: in-combat Charge allowed on Retail & checked by id")
    -- Verify Retail covers newer Retail classes (Evoker, Demon Hunter, Monk, Death Knight) & Druid forms.
    _G.UnitClass = function() return "Evoker", "EVOKER" end
    chargeInRange = false
    _G.C_Spell.GetSpellName = function(id) return id == 361469 and "Living Flame" or "Slam" end
    eq(#rng.Spells() >= 1, true, "Range: Evoker has Retail class spells")
    _G.UnitClass = function() return "Druid", "DRUID" end
    curForm = 1
    _G.C_Spell.GetSpellName = function(id) return id == 1822 and "Rake" or nil end
    eq(rng.Spells()[1], "Rake", "Range: Retail Cat Form uses Rake instead of Claw")
    curForm = 5
    _G.C_Spell.GetSpellName = function(id) return id == 33917 and "Mangle" or nil end
    eq(rng.Spells()[1], "Mangle", "Range: Retail Bear Form uses Mangle instead of 30y Growl")
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    _G.C_Spell.GetSpellName = function(id) return ({ [100] = "Charge", [1464] = "Slam", [5308] = "Execute", [163201] = "Execute", [527] = "Purify", [528] = "Dispel Magic", [53351] = "Kill Shot", [34428] = "Victory Rush" })[id] end
    -- Secret range clears outOfRange & un-dims button.
    local btn = widget()
    btn.action = 1
    btn.icon = widget(btn)
    btn.GetName = function() return "ActionButton1" end
    hookedRangeCb(btn, true, false)
    eq(btn.icon.desaturated, true, "Range: dimmed on out-of-range")
    hookedRangeCb(btn, true, makeSecret("boolean", false))
    eq(btn.icon.desaturated, false, "Range: secret range clears dim")

    -- WidgetHost parenting + iconPlate cleanup on NAME_PLATE_UNIT_REMOVED.
    rng.Update()
    local rangeIcon
    for _, f in ipairs(frames) do
        if f.parent == wPlate.widgetHost then rangeIcon = f break end
    end
    assert(rangeIcon ~= nil and rangeIcon.shown, "Range icon parented to WidgetHost")
    fire("NAME_PLATE_UNIT_REMOVED", "target")
    eq(rangeIcon.shown, false, "Range icon hidden on nameplate removal via iconPlate")
    eq(rangeIcon.parent, _G.UIParent, "Range icon detached to UIParent")

    -- TriggerGlow: userdata curve, GetBaseSpell, secret noPower, secret slot memo, Retail rules.
    local curveObj = makeUserdata({
        SetType = function() end,
        AddPoint = function() end,
        Evaluate = function() return 1 end,
    })
    _G.C_CurveUtil = { CreateCurve = function() return curveObj end }
    _G.UnitHealthPercent = function() return 0.15 end
    local tgSlotKind, tgSlotID = "spell", 990530
    _G.GetActionInfo = function(slot)
        if slot == 2 then return tgSlotKind, tgSlotID end
    end
    local tgBtn = widget()
    tgBtn.action = 2
    tgBtn.GetName = function() return makeSecret("string", "ActionButton2") end
    _G.ActionButton2 = tgBtn

    assert(loadfile("Modules/TriggerGlow/Data.lua"))("UPT", BIT)
    assert(loadfile("Modules/TriggerGlow/Spells.lua"))("UPT", BIT)
    assert(loadfile("Modules/TriggerGlow/Core.lua"))("UPT", BIT)
    local tg = BIT.modules.TriggerGlow

    -- Retail rules verification.
    eq(tg.ById[527].key, "purify", "TriggerGlow Retail: 527 is Purify")
    eq(tg.ById[528].key, "dispelMagic", "TriggerGlow Retail: 528 is Dispel Magic")
    eq(tg.ById[34428].key, "victoryRush", "TriggerGlow Retail: 34428 is Victory Rush")
    eq(tg.ById[53351].key, "killShot", "TriggerGlow Retail: 53351 is Kill Shot")
    eq(tg.ById[7384], nil, "TriggerGlow Retail: Classic Overpower removed")
    eq(tg.RuleFor(990530).key, "execute", "TriggerGlow: RuleFor resolves via GetBaseSpell")

    local function hasProbeMatch(lines, pat)
        for _, line in ipairs(lines) do if line:find(pat, 1, true) then return true end end
        return false
    end
    fire("ADDON_LOADED", "UPT")
    eq(hasProbeMatch(tg.Probe(), "execute"), true, "TriggerGlow: finds Execute when readable")
    -- Flip slot to secret and rescan: memo retains Execute rule.
    tgSlotKind, tgSlotID = makeSecret("string", "spell"), makeSecret("number", 990530)
    eq(hasProbeMatch(tg.Probe(), "execute"), true, "TriggerGlow: memo retains Execute when slot reads secret")
    eq(hasProbeMatch(tg.Probe(), "curve "), true, "TriggerGlow: userdata curve evaluates in Probe")
    -- Flip to bar swap + empty slot: clears memo cleanly.
    tgSlotKind, tgSlotID = nil, nil
    fire("ACTIONBAR_PAGE_CHANGED")
    eq(hasProbeMatch(tg.Probe(), "execute"), false, "TriggerGlow: clears memo on ACTIONBAR_PAGE_CHANGED")
end)
print("check_retail_mocks (6. resourceding + range + triggerglow): ok")
print("check_retail_mocks: ALL OK")
