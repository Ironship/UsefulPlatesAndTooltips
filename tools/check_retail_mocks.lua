-- Mock verification for the Retail paths that cannot be checked without a game client:
-- parser wordings (weapon %, multi-hit, schools, empower, periodic ranges, percent absorbs,
-- Mend Pet), the Retail DoT spell list and DK applying-ability delivery through a booted
-- DoTInfo, and HealPrediction vertical/overheal layouts plus SDI percent-absorb sizing.
-- Run from the repository root: lua tools/check_retail_mocks.lua

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)))
end

---------------------------------------------------------------------------------------------
-- 1. Parser retail wordings (no game API needed)
---------------------------------------------------------------------------------------------
do
    local modules = {}
    local BIT = { Module = function(name)
        modules[name] = modules[name] or {}
        return modules[name]
    end }
    local function load(path) assert(loadfile(path))("UPT", BIT) end
    for _, file in ipairs({ "Parser.lua", "Parser_enUS.lua", "Parser_deDE.lua", "Parser_ruRU.lua" }) do
        load("Modules/SpellDamageInfo/" .. file)
    end
    local Parser = modules.SpellDamageInfo.Parser

    -- Weapon-% wording under the Retail veto (noWeapon): percentage kept, flat bonus dropped.
    local e = Parser.Read("A strike that deals 150% weapon damage plus an additional 15 to 20 damage.", "en", true)
    eq(e.show, "weapon", "weapon retail: show")
    eq(e.weapon.pct, 150, "weapon retail: pct")
    eq(e.weapon.bonus, 0, "weapon retail: bonus zeroed")
    eq(e.weapon.bonusMax, 0, "weapon retail: bonusMax zeroed")
    local forever = Parser.Read("A strike that deals 150% weapon damage plus an additional 15 to 20 damage.", "en", false)
    eq(forever.weapon.bonus, 15, "weapon forever: bonus kept")

    -- Multi-hit totals (EN both wordings, DE -mal).
    e = Parser.Read("A barrage that strikes 3 times for 100 to 120 Fire damage.", "en")
    eq(e.special.direct.min, 300, "multihit en range: min totaled")
    eq(e.special.direct.max, 360, "multihit en range: max totaled")
    eq(e.special.hitTotal, true, "multihit en range: hitTotal")
    e = Parser.Read("Falling shelves deal 100 Fire damage to the target 3 times.", "en")
    eq(e.special.direct.min, 300, "multihit en trailing: totaled")
    e = Parser.Read("Schl\195\164gt 3-mal f\195\188r 100 bis 120 Feuerschaden zu.", "de")
    eq(e.special.direct.min, 300, "multihit de: min totaled")
    eq(e.special.direct.max, 360, "multihit de: max totaled")

    -- School classification: "points of Fire damage" and parenthesised school.
    e = Parser.Read("Deals 50 points of Fire damage.", "en")
    eq(e.parsed.direct.min, 50, "school points-of: amount")
    eq(e.parsed.school, "fire", "school points-of: fire")
    e = Parser.Read("Deals 50 damage (Frost).", "en")
    eq(e.parsed.school, "frost", "school paren en: frost")
    e = Parser.Read("Verursacht 50 Schaden (Feuer).", "de")
    eq(e.parsed.school, "fire", "school paren de: fire")

    -- Empowered spells are suppressed (charge level decides the amount).
    e = Parser.Read("Empower the flame, dealing 100 Fire damage.", "en")
    eq(e.show, nil, "empower: no show")
    eq(e.empowered, true, "empower: flag")
    eq(e.unread, "empowered", "empower: unread kind")

    -- Periodic range averages instead of refusing.
    e = Parser.Read("Deals 10 to 11 Shadow damage every 1 sec for 6 sec.", "en")
    eq(e.parsed.dot.total, 63, "periodic range: averaged total")
    eq(e.parsed.dot.duration, 6, "periodic range: duration")

    -- Percent absorb special.
    e = Parser.Read("A sacred shield absorbs damage equal to 20% of the target's maximum health.", "en")
    eq(e.special.absorbPercent, 20, "percent absorb: parsed")

    -- Mend Pet: a plain heal (pet reason kept out of HealPrediction), not petheal.
    e = Parser.Read("Heals your pet for 500 health over 6 sec.", "en")
    eq(e.parsed.hot.total, 500, "mend pet en: hot total")
    eq(e.parsed.petHeal, nil, "mend pet en: not petheal")
    eq(e.healing.reason, "pet", "mend pet en: pet reason")
    e = Parser.Read("Heilt Euer Tier um 500 Gesundheit \195\188ber 6 Sek.", "de")
    eq(e.parsed.hot.total, 500, "mend pet de: hot total")
    eq(e.healing.reason, "pet", "mend pet de: pet reason")
end

---------------------------------------------------------------------------------------------
-- 2. DoTInfo Retail.lua in isolation: spell ids, applier delivery, recipient rules, parser
---------------------------------------------------------------------------------------------
do
    local SECRET = setmetatable({}, { __index = function() error("secret read") end })
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.issecretvalue = function(v) return v == SECRET end
    _G.C_Spell = { GetBaseSpell = function(id) return id end, GetOverrideSpell = function(id) return id end }
    _G.Enum = { PowerType = { ComboPoints = 4, Mana = 0 } }
    _G.UnitPower = function() return 3 end
    _G.UnitPowerMax = function() return 5 end
    _G.GetLocale = function() return "enUS" end
    _G.UnitExists = function(u) return u == "target" end
    _G.UnitName = function(u) return u == "target" and "Wolf" or nil end
    _G.UnitGUID = function(u) return u == "target" and "Creature-0-1" or nil end
    _G.UnitCanAttack = function() return true end
    _G.UnitIsUnit = function(a, b) return a == b end
    _G.UnitIsDeadOrGhost = function() return false end

    local modules = {}
    local BIT = {
        Module = function(name)
            modules[name] = modules[name] or {}
            return modules[name]
        end,
        IsSecret = function(v) return v == SECRET end,
        SafeCall = function(fn, ...)
            if type(fn) ~= "function" then return nil end
            local ok, v = pcall(fn, ...)
            if ok and v ~= SECRET then return v end
            return nil
        end,
    }
    local ns = BIT.Module("DoTInfo")
    ns._selectedEnemyKey = function() return "k1" end
    assert(loadfile("Modules/DoTInfo/Retail.lua"))("UPT", BIT)
    local R = ns.Retail
    assert(R, "Retail table must exist on a 12.x build")

    eq(R.SpellID(361469), 361469, "living flame: cast id tracked")
    eq(R.SpellID(356995), nil, "disintegrate: not a tracked DoT")
    eq(R.AppliedDisease(49184), 55095, "howling blast applies frost fever")
    eq(R.AppliedDisease(375982), 188389, "primordial wave applies flame shock")
    eq(R.AppliedDisease(172), nil, "corruption is not an applier")

    local total, school, duration = R.Parse(44457,
        "After 12 sec or when dispelled, the target explodes, taking 100 Fire damage over 2 sec, and then exploding to deal an additional 50 Fire damage.")
    eq(total, 150, "living bomb: tick plus explosion")
    eq(school, 4, "living bomb: fire school")
    eq(duration, 2, "living bomb: duration")
    total, _, duration = R.Parse(27243,
        "Causes 50 Shadow damage and an additional 200 Shadow damage over 14 sec.")
    eq(total, 200, "seed of corruption: over-time part")
    eq(duration, 14, "seed of corruption: duration")

    eq(R.Recipient(nil, 361469), nil, "living flame: hidden name never defaults to the enemy")
    eq(R.Recipient(nil, 172), "k1", "hidden name: selected enemy default kept")
    eq(R.Recipient("Wolf", 361469), R.UnitKey("target"), "living flame: readable enemy recipient")
end

print("check_retail_mocks (parser + retail spells): ok")

---------------------------------------------------------------------------------------------
-- 3. Booted DoTInfo: a DK applying ability delivers its disease; Living Bomb totals its explosion
---------------------------------------------------------------------------------------------
do
    local now = 100
    local frames = {}
    local unpackValues = unpack or table.unpack
    local function widget(parent)
        local w = { parent = parent, children = {}, width = 126, height = 20, shown = true, scripts = {}, points = {} }
        if parent then parent.children[#parent.children + 1] = w end
        local methods = {
            SetPoint = function(self, point, relativeTo, relativePoint, x, y)
                self.points[#self.points + 1] = { point = point, relativePoint = relativePoint, x = x, y = y }
            end,
            ClearAllPoints = function(self) self.points = {} end,
            SetSize = function(self, width, height) self.width, self.height = width, height end,
            SetWidth = function(self, width) self.width = width end,
            SetHeight = function(self, height) self.height = height end,
            SetAllPoints = function(self, other) if other then self.width, self.height = other.width, other.height end end,
            GetWidth = function(self) return self.width end,
            GetHeight = function(self) return self.height end,
            GetParent = function(self) return self.parent end,
            GetFrameStrata = function() return "MEDIUM" end,
            GetFrameLevel = function() return 1 end,
            IsForbidden = function() return false end,
            SetShown = function(self, value) self.shown = value end,
            Show = function(self) self.shown = true end,
            Hide = function(self) self.shown = false end,
            IsShown = function(self) return self.shown end,
            SetScript = function(self, event, callback) self.scripts[event] = callback end,
            GetScript = function(self, event) return self.scripts[event] end,
            CreateFontString = function() return widget() end,
            CreateTexture = function() return widget() end,
            CreateAnimationGroup = function() return widget() end,
            CreateAnimation = function() return widget() end,
            GetStatusBarTexture = function(self)
                if not self.statusTexture then self.statusTexture = widget(self) end
                return self.statusTexture
            end,
        }
        return setmetatable(w, { __index = function(_, key)
            if methods[key] then return methods[key] end
            if type(key) == "string" and key:match("^[A-Z]") then return function() end end
        end })
    end
    _G.unpack = unpackValues
    _G.strtrim = function(s) return (tostring(s):match("^%s*(.-)%s*$")) or "" end
    _G.strlower, _G.strupper, _G.strfind, _G.strmatch = string.lower, string.upper, string.find, string.match
    _G.UIParent = widget()
    _G.CreateFrame = function(_, name, parent)
        local f = widget(parent or _G.UIParent)
        frames[#frames + 1] = f
        return f
    end
    _G.GetTime = function() return now end
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.issecretvalue = function() return false end
    _G.SlashCmdList = {}
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    _G.UnitClass = function() return "Death Knight", "DEATHKNIGHT" end
    _G.UnitExists = function(u) return u == "target" end
    _G.UnitName = function(u) return u == "target" and "Wolf" or nil end
    _G.UnitGUID = function(u) return u == "target" and "Creature-0-1" or nil end
    _G.UnitCanAttack = function() return true end
    _G.UnitIsUnit = function(a, b) return a == b end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.IsPlayerSpell = function() return false end
    _G.InCombatLockdown = function() return false end
    _G.Enum = { PowerType = { Mana = 0, Rage = 1, Focus = 2, Energy = 3, ComboPoints = 4, Runes = 5,
        RunicPower = 6, SoulShards = 7, HolyPower = 9, Maelstrom = 11, Chi = 12, Insanity = 13,
        ArcaneCharges = 16, Fury = 17, Pain = 18, Essence = 19 } }
    local spellNames = { [55095] = "Frost Fever", [49184] = "Howling Blast", [44457] = "Living Bomb" }
    local spellDescs = {
        [55095] = "Deals 120 Nature damage over 12 sec.",
        [49184] = "Causes 300 Frost damage to the main target.",
        [44457] = "After 12 sec or when dispelled, the target explodes, taking 100 Fire damage over 2 sec, and then exploding to deal an additional 50 Fire damage.",
    }
    _G.C_Spell = {
        GetSpellName = function(id) return spellNames[id] end,
        GetSpellDescription = function(id) return spellDescs[id] end,
        GetSpellInfo = function(id) return spellNames[id] and { name = spellNames[id], castTime = 0 } or nil end,
        GetBaseSpell = function(id) return id end,
        GetOverrideSpell = function(id) return id end,
    }
    _G.C_SpellBook = { GetNumSpellBookSkillLines = function() return 0 end }
    _G.C_NamePlate = { GetNamePlateForUnit = function() return nil end }

    local BIT = {}
    assert(loadfile("Core/Init.lua"))("UPT", BIT)
    BIT.L = function(s) return s end
    assert(loadfile("Modules/DoTInfo/Locale.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/Retail.lua"))("UPT", BIT)
    assert(loadfile("Modules/DoTInfo/Core.lua"))("UPT", BIT)
    local ns = BIT.modules.DoTInfo
    assert(ns and ns.Retail, "DoTInfo must boot in Retail mode")

    local function fire(event, ...)
        for _, frame in ipairs(frames) do
            local handler = frame.scripts and frame.scripts.OnEvent
            if handler then pcall(handler, frame, event, ...) end
        end
    end
    fire("ADDON_LOADED", "UPT")

    local function cast(spellID, guid)
        fire("UNIT_SPELLCAST_SENT", "player", "Wolf", guid, spellID)
        fire("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spellID)
    end
    local function findEntry(name)
        for _, entry in ipairs(ns.dotBreakdownForUnit("target") or {}) do
            if entry.name == name then return entry end
        end
        return nil
    end

    cast(49184, "guid-frost")
    local frost = assert(findEntry("Frost Fever"), "Howling Blast must deliver Frost Fever")
    eq(frost.damage, 120, "frost fever: disease total from its own description")
    eq(frost.spellID, 55095, "frost fever: tracked under the disease id")

    cast(44457, "guid-bomb")
    local bomb = assert(findEntry("Living Bomb"), "Living Bomb must track")
    eq(bomb.damage, 150, "living bomb: tick plus explosion")
end

print("check_retail_mocks (dotinfo delivery): ok")

---------------------------------------------------------------------------------------------
-- 4. SpellDamageInfo.Compute (percent absorb, retail weapon view) and HealPrediction
--    vertical + overheal layouts, booted with recording widget stubs
---------------------------------------------------------------------------------------------
do
    local frames = {}
    local unpackValues = unpack or table.unpack
    local function widget(parent)
        local w = { parent = parent, children = {}, width = 126, height = 20, shown = true,
            scripts = {}, points = {}, orientation = "HORIZONTAL", reverseFill = false }
        if parent then parent.children[#parent.children + 1] = w end
        local methods = {
            SetPoint = function(self, point, relativeTo, relativePoint, x, y)
                self.points[#self.points + 1] = { point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y }
            end,
            ClearAllPoints = function(self) self.points = {} end,
            SetSize = function(self, width, height) self.width, self.height = width, height end,
            SetWidth = function(self, width) self.width = width end,
            SetHeight = function(self, height) self.height = height end,
            SetAllPoints = function(self, other) if other then self.width, self.height = other.width, other.height end end,
            GetWidth = function(self) return self.width end,
            GetHeight = function(self) return self.height end,
            GetParent = function(self) return self.parent end,
            GetName = function(self) return self.name end,
            GetFrameStrata = function() return "MEDIUM" end,
            GetFrameLevel = function() return 1 end,
            SetFrameLevel = function() end,
            IsForbidden = function() return false end,
            SetShown = function(self, value) self.shown = value end,
            Show = function(self) self.shown = true end,
            Hide = function(self) self.shown = false end,
            IsShown = function(self) return self.shown end,
            SetStatusBarTexture = function(self, value) self.texture = value end,
            GetStatusBarTexture = function(self)
                if not self.statusTexture then self.statusTexture = widget(self) end
                return self.statusTexture
            end,
            SetMinMaxValues = function(self, min, max) self.min, self.max = min, max end,
            SetValue = function(self, value) self.value = value end,
            SetOrientation = function(self, value) self.orientation = value end,
            GetOrientation = function(self) return self.orientation end,
            SetReverseFill = function(self, value) self.reverseFill = value end,
            GetReverseFill = function(self) return self.reverseFill end,
            SetScript = function(self, event, callback) self.scripts[event] = callback end,
            CreateFontString = function(self) local f = widget(self); self.fontString = f; return f end,
            CreateTexture = function() return widget() end,
            CreateAnimationGroup = function() return widget() end,
            CreateAnimation = function() return widget() end,
            SetText = function(self, value) self.text = value end,
            SetTextColor = function() end,
            SetFormattedText = function(self, fmt, value) self.text = string.format(fmt, value) end,
        }
        return setmetatable(w, { __index = function(_, key)
            if methods[key] then return methods[key] end
            if type(key) == "string" and key:match("^[A-Z]") then return function() end end
        end })
    end
    _G.unpack = unpackValues
    _G.UIParent = widget()
    _G.CreateFrame = function(_, name, parent)
        local f = widget(parent or _G.UIParent)
        f.name = name
        frames[#frames + 1] = f
        return f
    end
    local SECRET = setmetatable({}, { __index = function() error("secret read") end })
    _G.issecretvalue = function(v) return v == SECRET end
    _G.GetTime = function() return 100 end
    _G.GetBuildInfo = function() return "12.1.7.71423", "", "", 120107 end
    _G.SlashCmdList = {}
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    _G.UnitExists = function(u) return u == "target" or u == "player" end
    _G.UnitName = function(u) return u == "target" and "Wolf" or "Alistary" end
    _G.UnitGUID = function(u) return u == "target" and "Creature-0-1" or "Player-1" end
    _G.UnitFullName = function(u) return _G.UnitName(u), "Realm" end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.UnitHealthMax = function() return 1000 end
    _G.UnitDamage = function() return 10, 20 end
    _G.UnitRangedDamage = function() return 10, 20 end
    _G.UnitAttackPower = function() return 100, 0, 0 end
    _G.UnitRangedAttackPower = function() return 100, 0, 0 end
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    _G.InCombatLockdown = function() return false end
    _G.UnitGetIncomingHeals = function() return 400 end
    _G.C_Spell = {
        GetSpellDescription = function(id)
            if id == 990001 then return "Absorbs damage equal to 20% of the target's maximum health." end
            if id == 990002 then return "A strike that deals 150% weapon damage plus an additional 15 to 20 damage." end
        end,
        GetSpellName = function(id) return ({ [990001] = "Sacred Shield", [990002] = "Crushing Blow" })[id] end,
        GetSpellInfo = function(id) return { name = "X", castTime = 0 } end,
        GetBaseSpell = function(id) return id end,
        GetOverrideSpell = function(id) return id end,
    }
    _G.C_SpellBook = { GetNumSpellBookSkillLines = function() return 0 end }

    local settings
    local modules = {
        SpellDamageInfo = { L = {}, Format = { Short = function(v) return tostring(v) end,
            Thousands = function(v) return tostring(v) end }, DescriptionLang = function() return "en" end },
        HealPrediction = {},
    }
    local BIT = {
        modules = modules,
        Settings = function(_, defaults)
            settings = {}
            for key, value in pairs(defaults) do settings[key] = value end
            return settings
        end,
        ShouldRun = function() return true end,
        Say = function() end,
        IsRetail = function() return true end,
        IsSecret = function(v) return v == SECRET end,
        SafeCall = function(fn, ...)
            if type(fn) ~= "function" then return nil end
            local ok, v = pcall(fn, ...)
            return ok and v or nil
        end,
        Looks = {
            Palette = {},
            Rgb = function() return { 0.35, 1, 0.45 } end,
            Texture = function() return { path = "test", raw = false, tiled = false } end,
        },
        UI = { BarMask = { ApplyToBar = function() end, Refresh = function() end } },
    }
    BIT.Module = function(name)
        modules[name] = modules[name] or {}
        return modules[name]
    end
    local function load(path) assert(loadfile(path))("UPT", BIT) end
    for _, file in ipairs({ "Parser.lua", "Parser_enUS.lua", "Parser_deDE.lua", "Estimate.lua", "Core.lua" }) do
        load("Modules/SpellDamageInfo/" .. file)
    end
    local function fireAll(event, ...)
        for _, frame in ipairs(frames) do
            local handler = frame.scripts and frame.scripts.OnEvent
            if handler then pcall(handler, frame, event, ...) end
        end
    end
    fireAll("ADDON_LOADED", "UPT")
    local sdi = modules.SpellDamageInfo
    if sdi._core and sdi._core.readWeapon then pcall(sdi._core.readWeapon) end

    local absorbView = sdi.Compute(990001)
    assert(absorbView and absorbView.absorb == 200,
        "percent absorb: 20% of max health 1000 must be 200, got " .. tostring(absorbView and absorbView.absorb))
    local weaponView = sdi.Compute(990002)
    assert(weaponView and weaponView.weapon, "weapon retail: Compute must produce a weapon view")
    eq(weaponView.weapon.pct, 150, "weapon retail compute: pct kept")
    eq(weaponView.weapon.bonus, 0, "weapon retail compute: flat bonus dropped")

    load("Modules/HealPrediction/Core.lua")
    fireAll("ADDON_LOADED", "UPT")
    local heal = modules.HealPrediction
    assert(settings and settings.player == true, "heal settings must be captured from defaults")

    local function hasPoint(frame, point, relativePoint)
        for _, p in ipairs(frame.points or {}) do
            if p.point == point and p.relativePoint == relativePoint then return true end
        end
        return false
    end

    -- Vertical bar: clips anchor on the fill's moving top edge (BOTTOMLEFT at TOPLEFT),
    -- and the overheal clip sits past the bar's top end. A stubbed HoT band shows the
    -- over-hot clip too so its anchor is checked as well.
    settings.overheal = true
    heal.Hots = { AmountFor = function() return 300 end }
    local vBar = widget()
    vBar.orientation, vBar.width, vBar.height = "VERTICAL", 20, 126
    heal.UpdateBar("target", vBar, true)
    eq(#vBar.children >= 5, true, "vertical: overlay layers created")
    eq(hasPoint(vBar.children[2], "BOTTOMLEFT", "TOPLEFT"), true, "vertical: own clip anchored above the fill edge")
    eq(hasPoint(vBar.children[5], "BOTTOMLEFT", "TOPLEFT"), true, "vertical: overheal clip past the top end")
    eq(vBar.children[5].shown, true, "vertical: overheal clip shown")
    -- The band StatusBars must be VERTICAL themselves (a default StatusBar fills across its
    -- width) and filled upward without reverse on a bar that fills upward.
    local ownBar, overClip = vBar.children[2].children[1], vBar.children[5]
    eq(ownBar.orientation, "VERTICAL", "vertical: own band bar orientation")
    eq(ownBar.reverseFill, false, "vertical: own band fills upward")
    eq(hasPoint(ownBar, "BOTTOMLEFT", "BOTTOMLEFT"), true, "vertical: own band starts at the clip bottom")
    -- Overheal bar grows from the green's moving edge (the fill's TOP), never from its bottom.
    local overBar = overClip.children[1]
    eq(overBar.orientation, "VERTICAL", "vertical: overheal bar orientation")
    eq(overBar.reverseFill, false, "vertical: overheal bar fills upward")
    eq(hasPoint(overBar, "BOTTOMLEFT", "TOPLEFT"), true, "vertical: overheal bar anchored at the fill top edge")
    eq(hasPoint(overBar, "BOTTOMLEFT", "BOTTOMLEFT"), false, "vertical: overheal bar not anchored at the fill bottom")
    -- Over-hot clip (children[4]) sits past the top end and its bar grows from the preceding
    -- band's moving edge (the fill's top), never from its static bottom.
    local overHotClip = vBar.children[4]
    eq(overHotClip.shown, true, "vertical: over-hot clip shown with a HoT band")
    local overHotBar = overHotClip.children[1]
    eq(overHotBar.orientation, "VERTICAL", "vertical: over-hot bar orientation")
    eq(overHotBar.reverseFill, false, "vertical: over-hot bar fills upward")
    eq(hasPoint(overHotBar, "BOTTOMLEFT", "TOPLEFT"), true, "vertical: over-hot bar at the fill top edge")
    eq(hasPoint(overHotBar, "BOTTOMLEFT", "BOTTOMLEFT"), false, "vertical: over-hot bar not at the fill bottom")

    -- Vertical bar filling downward: clips and bars follow the bottom moving edge instead.
    local vRevBar = widget()
    vRevBar.orientation, vRevBar.width, vRevBar.height, vRevBar.reverseFill = "VERTICAL", 20, 126, true
    heal.UpdateBar("target", vRevBar, true)
    eq(hasPoint(vRevBar.children[2], "TOPLEFT", "BOTTOMLEFT"), true, "vertical reversed: own clip below the fill edge")
    local revOwn = vRevBar.children[2].children[1]
    eq(revOwn.orientation, "VERTICAL", "vertical reversed: own bar orientation")
    eq(revOwn.reverseFill, true, "vertical reversed: own bar fills downward")
    local revOver = vRevBar.children[5].children[1]
    eq(revOver.reverseFill, true, "vertical reversed: overheal bar fills downward")
    eq(hasPoint(revOver, "TOPLEFT", "BOTTOMLEFT"), true, "vertical reversed: overheal bar at the fill bottom edge")
    eq(hasPoint(revOver, "TOPLEFT", "TOPLEFT"), false, "vertical reversed: overheal bar not at the fill top")

    -- Horizontal control bar: clips anchor on the fill's right edge as before.
    local hBar = widget()
    hBar.orientation, hBar.width, hBar.height = "HORIZONTAL", 126, 20
    heal.UpdateBar("target", hBar, true)
    eq(hasPoint(hBar.children[2], "TOPLEFT", "TOPRIGHT"), true, "horizontal: own clip anchored right of the fill edge")
    eq(hasPoint(hBar.children[5], "TOPLEFT", "TOPRIGHT"), true, "horizontal: overheal clip past the right end")

    -- Overheal off (default): the beyond-end clips stay hidden.
    settings.overheal = false
    local offBar = widget()
    offBar.orientation, offBar.width, offBar.height = "HORIZONTAL", 126, 20
    heal.UpdateBar("target", offBar, true)
    eq(offBar.children[5].shown, false, "overheal off: beyond-end clip hidden")

    -- Secret direct-heal reading (combat): the number still shows through the
    -- TruncateWhenZero string, "~"-prefixed when Lua can join it, without failing the overlay.
    heal.Hots = nil
    _G.UnitGetIncomingHeals = function() return SECRET end
    _G.C_StringUtil = { TruncateWhenZero = function() return "400" end }
    local secBar = widget()
    secBar.orientation, secBar.width, secBar.height = "HORIZONTAL", 126, 20
    heal.UpdateBar("target", secBar, true)
    local secLabel = secBar.children[2].children[1].fontString
    eq(secLabel ~= nil and secLabel.shown, true, "secret label: shown")
    eq(secLabel.text, "~400", "secret label: ~number from TruncateWhenZero")
end

print("check_retail_mocks (sdi compute + heal layouts): ok")
