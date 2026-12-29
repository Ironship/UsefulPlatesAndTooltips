-- Regression tests for the DoesItDie v0.14.0 - v1.0.0 port:
--   * Core/UI.lua combat-safe close button (PR #96)
--   * Core/PlateLayout.lua Plater (PR #95) & Platynator UIParent/anchor guard (PR #92)
--   * CastPrediction/Talents.lua dual-config C_Traits reader (PR #90/#93) + Fire Power / Soul Siphon
--   * DoTInfo/DeathMark.lua DoT-window burst predictor + parser (PR #91)
--   * DoTInfo/Modifiers.lua dynamic combat talents + Improved Kidney Shot + PR #93 safe migration

local function loadChunk(path, ...)
    local chunk, err = loadfile(path)
    assert(chunk, "failed to load " .. path .. ": " .. tostring(err))
    return chunk(...)
end

local now = 100
_G.GetTime = function() return now end
_G.GetBuildInfo = function() return "1.60.0", "70938" end
_G.issecretvalue = function() return false end
_G.UnitExists = function() return false end
_G.UnitClass = function() return "Druid", "DRUID" end
_G.InCombatLockdown = function() return false end
_G.IsPlayerSpell = function() return false end
_G.C_NamePlate = { GetNamePlateForUnit = function() return nil end }
_G.UIParent = {
    _children = {},
    GetChildren = function(self) return table.unpack(self._children) end,
}

local function makeFrame(objType)
    local f = {
        _type = objType or "Frame",
        _shown = true,
        _visible = true,
        _scripts = {},
        _points = {},
        _children = {},
    }
    function f:GetObjectType() return self._type end
    function f:IsForbidden() return false end
    function f:IsShown() return self._shown end
    function f:IsVisible() return self._visible and self._shown end
    function f:GetEffectiveAlpha() return 1 end
    function f:Show() self._shown = true end
    function f:Hide() self._shown = false end
    function f:SetScript(k, fn) self._scripts[k] = fn end
    function f:GetScript(k) return self._scripts[k] end
    function f:RegisterEvent() end
    function f:UnregisterEvent() end
    function f:SetPoint(p, rel, rp, x, y) self._points[1] = { p, rel, rp, x, y } end
    function f:GetPoint(i) local pt = self._points[i or 1]; if pt then return table.unpack(pt) end end
    function f:GetParent() return self._parent end
    function f:SetParent(p) self._parent = p end
    function f:GetChildren() return table.unpack(self._children) end
    function f:SetSize() end
    function f:SetFrameStrata() end
    function f:SetToplevel() end
    function f:SetClampedToScreen() end
    function f:EnableMouse() end
    function f:SetMovable() end
    function f:RegisterForDrag() end
    function f:CreateFontString()
        return { SetPoint = function() end, SetText = function() end, SetTextColor = function() end }
    end
    return f
end

_G.CreateFrame = function(objType, _, parent)
    local f = makeFrame(objType)
    f._parent = parent
    return f
end

-- Build shared BIT namespace via Core/Init.lua + Core/PlateLayout.lua + Core/UI.lua
local BIT = {}
loadChunk("Core/Init.lua", "UsefulPlatesAndTooltips", BIT)
BIT.L = function(s) return s end
BIT.Style = { ApplyWindow = function() return false end }
loadChunk("Core/PlateLayout.lua", "UsefulPlatesAndTooltips", BIT)
loadChunk("Core/UI.lua", "UsefulPlatesAndTooltips", BIT)

---------------------------------------------------------------------------
-- 1. Core/UI.lua combat-safe close button (PR #96)
---------------------------------------------------------------------------
do
    local frame, _, close = BIT.UI.NativeWindow("TestWin", "Title", 300, 200)
    frame:Show()
    assert(frame:IsShown(), "window must show before close test")
    assert(type(close:GetScript("OnClick")) == "function", "fallback close button must set direct OnClick")
    close:GetScript("OnClick")()
    assert(not frame:IsShown(), "close button must hide frame directly in combat")
end

---------------------------------------------------------------------------
-- 2. Core/PlateLayout.lua Plater (PR #95) & Platynator (PR #92)
---------------------------------------------------------------------------
do
    -- Plater v664 with unitFramePlater + PlaterOnScreen = true
    local plate = makeFrame("Frame")
    local uf = makeFrame("Frame")
    local bar = makeFrame("StatusBar")
    uf.PlaterOnScreen = true
    uf.healthBar = bar
    plate.unitFramePlater = uf
    assert(BIT.Plate.WidgetHost(plate) == uf, "Plater WidgetHost must return unitFramePlater")
    local foundBar, path = BIT.Plate.HealthBar(plate, "nameplate1")
    assert(foundBar == bar and path == "Plater.unitFrame.healthBar", "Plater HealthBar mismatch: " .. tostring(path))

    -- Plater off-screen frame must NOT be returned even if PlateFrame == plate
    uf.PlaterOnScreen = false
    uf.PlateFrame = plate
    assert(BIT.Plate.WidgetHost(plate) == plate, "Plater off-screen frame must not host widgets")

    -- Legacy Plater mock (PlaterOnScreen == nil, PlateFrame == plate) still works
    local plate2 = makeFrame("Frame")
    local uf2 = makeFrame("Frame")
    uf2.PlateFrame = plate2
    uf2.healthBar = makeFrame("StatusBar")
    plate2.unitFrame = uf2
    assert(BIT.Plate.WidgetHost(plate2) == uf2, "Legacy Plater PlateFrame fallback must keep working")

    -- Platynator: display parented to UIParent, anchored to plate vs stale display anchored elsewhere
    _G.Platynator = {}
    local plateA = makeFrame("Frame")
    local plateB = makeFrame("Frame")
    local staleBar = makeFrame("StatusBar")
    local goodBar = makeFrame("StatusBar")

    local staleDisplay = makeFrame("Frame")
    staleDisplay._parent = _G.UIParent
    staleDisplay.unit = "nameplate1"
    staleDisplay:SetPoint("CENTER", plateB, "CENTER", 0, 0) -- stale: anchored to plateB!
    staleDisplay.widgets = { { details = { kind = "health" }, statusBar = staleBar, IsShown = function() return true end } }

    local goodDisplay = makeFrame("Frame")
    goodDisplay._parent = _G.UIParent
    goodDisplay.unit = "nameplate1"
    goodDisplay:SetPoint("CENTER", plateA, "CENTER", 0, 0)
    goodDisplay.widgets = { { details = { kind = "health" }, statusBar = goodBar, IsShown = function() return true end } }

    _G.UIParent._children = { staleDisplay, goodDisplay }
    local pBar, pPath = BIT.Plate.HealthBar(plateA, "nameplate1")
    assert(pBar == goodBar and pPath == "Platynator.widgets.health.statusBar",
        "Platynator must pick display anchored to plateA, got: " .. tostring(pPath))

    -- Hidden health widget must be skipped
    goodDisplay.widgets[1].IsShown = function() return false end
    now = now + 5
    local noneBar = BIT.Plate.HealthBar(plateA, "nameplate1")
    assert(noneBar ~= goodBar, "Platynator hidden health widget must be skipped")

    local probe = BIT.Plate.PlatynatorProbe(plateA, "nameplate1")
    assert(type(probe) == "string" and probe:find("onPlate=true", 1, true), "PlatynatorProbe output invalid: " .. tostring(probe))

    -- Non-nameplate unit token ("target", e.g. from CastPrediction) must resolve plateUnit(plate)
    -- instead of comparing "target" against display.unit ("nameplate3") and poisoning lookupCache.
    local plateC = makeFrame("Frame")
    plateC.namePlateUnitToken = "nameplate3"
    local cBar1 = makeFrame("StatusBar")
    local cDisp1 = makeFrame("Frame")
    cDisp1._parent = plateC
    cDisp1.unit = "nameplate3"
    cDisp1:SetPoint("CENTER", plateC, "CENTER", 0, 0)
    cDisp1.widgets = { { details = { kind = "health" }, statusBar = cBar1, IsShown = function() return true end } }
    plateC._children = { cDisp1 }
    local tBar, tPath = BIT.Plate.HealthBar(plateC, "target")
    assert(tBar == cBar1 and tPath == "Platynator.widgets.health.statusBar",
        "Platynator must resolve non-nameplate unit token ('target') via plateUnit, got: " .. tostring(tPath))

    -- Swapping displays (Platynator UnitDesignChange hides old bar, shows new child display on plate)
    -- must invalidate the hidden bar and discover the replacement immediately (< LOOKUP_TTL / PLATY_RESCAN_INTERVAL).
    cBar1._visible = false
    cDisp1._shown = false
    local cBar2 = makeFrame("StatusBar")
    local cDisp2 = makeFrame("Frame")
    cDisp2._parent = plateC
    cDisp2.unit = "nameplate3"
    cDisp2:SetPoint("CENTER", plateC, "CENTER", 0, 0)
    cDisp2.widgets = { { details = { kind = "health" }, statusBar = cBar2, IsShown = function() return true end } }
    plateC._children = { cDisp1, cDisp2 }
    now = now + 0.05
    local swapBar = BIT.Plate.HealthBar(plateC, "nameplate3")
    assert(swapBar == cBar2, "Platynator hidden cached bar must be invalidated immediately on display swap")

    -- Initial nil race (plate queried before Platynator Install finishes) must recover on next beat (< 1.0s).
    local plateD = makeFrame("Frame")
    plateD.namePlateUnitToken = "nameplate4"
    assert(BIT.Plate.HealthBar(plateD, "nameplate4") == nil, "Expected nil before Platynator attaches display")
    local dBar = makeFrame("StatusBar")
    local dDisp = makeFrame("Frame")
    dDisp._parent = plateD
    dDisp.unit = "nameplate4"
    dDisp:SetPoint("CENTER", plateD, "CENTER", 0, 0)
    dDisp.widgets = { { details = { kind = "health" }, statusBar = dBar, IsShown = function() return true end } }
    plateD._children = { dDisp }
    now = now + 0.06
    assert(BIT.Plate.HealthBar(plateD, "nameplate4") == dBar, "Platynator plate must recover quickly after initial nil")

    _G.Platynator = nil
    _G.UIParent._children = {}
end

---------------------------------------------------------------------------
-- 3. CastPrediction/Talents.lua dual-config C_Traits reader + Fire Power / Soul Siphon
---------------------------------------------------------------------------
do
    local spellNames = {
        [1223246] = "Rend and Tear",
        [11124] = "Fire Power",
        [17804] = "Soul Siphon",
        [14174] = "Improved Kidney Shot",
        [426316] = "Shadow and Flame",
        [172] = "Verderbnis", -- German localized Corruption to verify localization!
        [18265] = "Lebensentzug",
        [980] = "Fluch der Pein",
        [689] = "Drain Life",
        [1120] = "Drain Soul",
    }
    _G.C_Spell = { GetSpellName = function(id) return spellNames[id] end }

    -- Simulate Forever bug from PR #93: active config (10494469) returns rank 0, combat config (759569) returns rank 5!
    _G.C_SpecializationInfo = {
        GetActiveSpecGroup = function() return 1 end,
        GetCombatConfigIDForSpecGroup = function() return 759569 end,
    }
    _G.C_ClassTalents = { GetActiveConfigID = function() return 10494469 end }
    local configs = {
        [759569] = {
            [1] = { entryIDs = { 101 }, activeEntry = { entryID = 101, rank = 5 }, activeRank = 5, maxRanks = 5 },
            [2] = { entryIDs = { 102 }, activeEntry = { entryID = 102, rank = 3 }, activeRank = 3, maxRanks = 3 },
            [3] = { entryIDs = { 103 }, activeEntry = { entryID = 103, rank = 3 }, activeRank = 3, maxRanks = 3 },
            [4] = { entryIDs = { 104 }, activeEntry = { entryID = 104, rank = 2 }, activeRank = 2, maxRanks = 2 },
            [5] = { entryIDs = { 105 }, activeEntry = { entryID = 105, rank = 5 }, activeRank = 5, maxRanks = 5 },
        },
        [10494469] = {
            [1] = { entryIDs = { 101 }, ranksPurchased = 0, maxRanks = 5 },
            [2] = { entryIDs = { 102 }, ranksPurchased = 0, maxRanks = 3 },
            [3] = { entryIDs = { 103 }, ranksPurchased = 0, maxRanks = 3 },
            [4] = { entryIDs = { 104 }, ranksPurchased = 0, maxRanks = 2 },
            [5] = { entryIDs = { 105 }, ranksPurchased = 0, maxRanks = 5 },
        },
    }
    local entries = {
        [101] = { definitionID = 201 },
        [102] = { definitionID = 202 },
        [103] = { definitionID = 203 },
        [104] = { definitionID = 204 },
        [105] = { definitionID = 205 },
    }
    local defs = {
        [201] = { spellID = 1223246 },
        [202] = { spellID = 11124 },
        [203] = { spellID = 17804 },
        [204] = { spellID = 14174 },
        [205] = { spellID = 426316 },
    }
    _G.C_Traits = {
        GetConfigInfo = function(id) return configs[id] and { treeIDs = { 1 } } or nil end,
        GetTreeNodes = function() return { 1, 2, 3, 4, 5 } end,
        GetNodeInfo = function(cfg, nid) return configs[cfg] and configs[cfg][nid] end,
        GetEntryInfo = function(_, eid) return entries[eid] end,
        GetDefinitionInfo = function(did) return defs[did] end,
    }

    loadChunk("Modules/CastPrediction/Talents.lua", "UsefulPlatesAndTooltips", BIT)
    local cp = BIT.Module("CastPrediction")
    cp._settings = function() return { useTalents = true, talentForce = {} } end

    local rank, src = BIT.Talents.NodeRank({ 1223246 }, "Rend and Tear")
    assert(rank == 5 and src == "tree", "Dual-config must pick combat config rank 5, got " .. tostring(rank) .. "/" .. tostring(src))
    assert(BIT.Talents.ReadSource():find("759569", 1, true), "ReadSource must mention combat config ID")

    -- Fire Power & Soul Siphon via BIT.DoTInfo.CountTargetEffects
    BIT.DoTInfo = {
        CountTargetEffects = function(_, school, names, cap)
            if school == 4 then return math.min(cap, 3) end
            if names and names["Verderbnis"] then return math.min(cap, 2) end
            return 0
        end,
    }
    local fpMult = cp.Talents.MultiplierFor("Fireball", "fire", "MAGE", 133)
    assert(math.abs(fpMult - 1.09) < 1e-6, "Fire Power 3/3 x3 Fire effects must be 1.09, got " .. tostring(fpMult))

    local ssMult = cp.Talents.MultiplierFor("Drain Life", "shadow", "WARLOCK", 689)
    assert(math.abs(ssMult - 1.24) < 1e-6, "Soul Siphon 3/3 x2 localized DoTs must be 1.24, got " .. tostring(ssMult))
end

---------------------------------------------------------------------------
-- 4. DoTInfo/Modifiers.lua (Improved Kidney Shot + Dynamic Talents + PR #93 Migration)
---------------------------------------------------------------------------
do
    local dotNs = BIT.Module("DoTInfo")
    dotNs.db = { ticks = {}, execRatios = {} }
    dotNs.trace = function() end
    dotNs.registerNameTable = function() end
    local dotsByTarget = {}
    dotNs.Internals = {
        dotsByTarget = dotsByTarget,
        unitKey = function(u) return u == "target" and "mob-1" or u end,
        getDb = function() return dotNs.db end,
        expectedTick = function(dot) return dot.tickAvg end,
        tickNumberAt = function(dot, at) return math.max(1, math.floor((at - dot.appliedAt) / dot.interval + 0.5)) end,
        isWaiting = function() return false end,
    }
    loadChunk("Modules/DoTInfo/Modifiers.lua", "UsefulPlatesAndTooltips", BIT)
    dotNs._tickFactor = function(dot, _, when)
        return dotNs.Amps.Factor(dot, when) * dotNs.Talents.TickFactor(dot, when)
    end
    dotNs._countEffects = function(key, schoolMask, names, cap, when, includeDot)
        local dots = key and dotsByTarget[key]
        when = when or now
        local count, seenSelf = 0, false
        for name, d in pairs(dots or {}) do
            if d.expiresAt and d.expiresAt >= when
                and ((schoolMask and d.school == schoolMask) or (names and names[name])) then
                count = count + 1
                if d == includeDot then seenSelf = true end
                if cap and count >= cap then return cap end
            end
        end
        if includeDot and not seenSelf and (not schoolMask or includeDot.school == schoolMask) then
            count = count + 1
            if cap and count >= cap then return cap end
        end
        return count
    end

    -- Druid: Rend and Tear on bleed + Ferocious Bite + PR #93 migration
    _G.UnitClass = function() return "Druid", "DRUID" end
    local rake = { name = "Rake", school = 1, targetKey = "mob-1", appliedAt = now, expiresAt = now + 9 }
    dotNs.Talents.OnDotCast(rake)
    assert(math.abs((rake.talentFactor or 0) - 1.15) < 1e-6, "Druid bleed must get 1.15 Rend and Tear factor")
    dotsByTarget["mob-1"] = { Rake = rake }
    local biteFactor, biteNames = dotNs.Talents.HitFactor("target", "Ferocious Bite", 1, now)
    assert(math.abs(biteFactor - 1.15) < 1e-6 and biteNames:find("Rend and Tear", 1, true),
        "Ferocious Bite must get Rend and Tear while bleeding, got " .. tostring(biteFactor))
    dotsByTarget["mob-1"] = nil
    local biteNoBleed = dotNs.Talents.HitFactor("target", "Ferocious Bite", 1, now)
    assert(math.abs(biteNoBleed - 1.0) < 1e-6, "Ferocious Bite without bleed must be 1.0")

    -- PR #93 safe migration: guessed rank 1 -> later real rank 5 -> subsequent nil
    local by1, saved1 = dotNs.Talents.MigrateRendAndTear({ factor = 1.03, guessed = true })
    assert(math.abs(by1 - (1.03 / 1.15)) < 1e-6 and saved1.guessed == false, "Guessed migration must refine to real rank")
    local by2 = dotNs.Talents.MigrateRendAndTear(saved1)
    assert(by2 == nil, "Sure migration must not run twice")

    -- Rogue: Improved Kidney Shot (2/2 -> +10%, 5 CP -> 6s) on Rupture & Eviscerate
    _G.UnitClass = function() return "Rogue", "ROGUE" end
    assert(dotNs.Amps.OnCast("mob-1", 408, "Kidney Shot", "Finishing move", nil, nil, "mob-1", 5) == true)
    local evisFactor = dotNs.Talents.HitFactor("target", "Eviscerate", 1, now + 5.5)
    assert(math.abs(evisFactor - 1.10) < 1e-6, "Eviscerate during 5-CP Kidney Shot must be 1.10, got " .. tostring(evisFactor))
    local evisAfter = dotNs.Talents.HitFactor("target", "Eviscerate", 1, now + 7)
    assert(math.abs(evisAfter - 1.0) < 1e-6, "Eviscerate after Kidney Shot expires must be 1.0")

    -- Mage: Fire Power (3/3 -> +3% per pure Fire DoT, ignores Frostfire 20) + Arcane Power (+30%)
    _G.UnitClass = function() return "Mage", "MAGE" end
    local fb = { name = "Fireball", school = 4, targetKey = "mob-1", appliedAt = now, expiresAt = now + 8 }
    local pyro = { name = "Pyroblast", school = 4, targetKey = "mob-1", appliedAt = now, expiresAt = now + 12 }
    local ffb = { name = "Frostfire Bolt", school = 20, targetKey = "mob-1", appliedAt = now, expiresAt = now + 12 }
    dotsByTarget["mob-1"] = { Fireball = fb, Pyroblast = pyro, ["Frostfire Bolt"] = ffb }
    assert(math.abs(dotNs.Talents.TickFactor(fb, now + 2) - 1.06) < 1e-6, "Fire Power 3/3 x2 pure Fire DoTs must be 1.06")
    dotNs.Talents.OnPlayerCast(12042, "Arcane Power", now)
    assert(math.abs(dotNs.Talents.TickFactor(fb, now + 2) - (1.06 * 1.30)) < 1e-6, "Arcane Power must multiply Fire Power")
    dotNs.Talents.Reset()

    -- Warlock: Shadow and Flame (5/5 -> +20% Shadow after Conflagrate, +20% Fire after Shadowburn)
    _G.UnitClass = function() return "Warlock", "WARLOCK" end
    dotNs.Talents.OnPlayerCast(17962, "Conflagrate", now)
    local sbFactor = dotNs.Talents.HitFactor("target", "Shadowburn", 32, now + 5)
    assert(math.abs(sbFactor - 1.20) < 1e-6, "Conflagrate must boost Shadowburn by 20%")
    dotNs.Talents.Reset()

    -- Warrior: Death Wish (+20% Physical for 30s)
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    dotNs.Talents.OnPlayerCast(12292, "Death Wish", now)
    local execFactor = dotNs.Talents.HitFactor("target", "Execute", 1, now + 10)
    assert(math.abs(execFactor - 1.20) < 1e-6, "Death Wish must boost Execute by 20%")
    dotNs.Talents.Reset()

    ---------------------------------------------------------------------------
    -- 5. DoTInfo/DeathMark.lua (PR #91)
    ---------------------------------------------------------------------------
    _G.UnitClass = function() return "Rogue", "ROGUE" end
    dotNs.Amps.Reset()
    dotNs.lists = {}
    loadChunk("Modules/DoTInfo/DeathMark.lua", "UsefulPlatesAndTooltips", BIT)
    dotNs.db.deathMark = "dots"

    local tooltip = "Finishing move:\n"
        .. "1 point: 12% stored, 350 damage cap\n"
        .. "2 points: 24% stored, 700 damage cap\n"
        .. "3 points: 36% stored, 1,050 damage cap\n"
        .. "4 points: 48% stored, 1,400 damage cap\n"
        .. "5 points: 60% stored, 1,750 damage cap"
    local caps, pcts = dotNs.DeathMark.Parse(tooltip)
    assert(caps and caps[3] == 1050 and caps[5] == 1750 and pcts[5] == 60, "DeathMark.Parse failed on comma thousands")

    local deTooltip = "|cffffffff1 Punkt:|r 12% gespeichert, 350 Schaden\n2 Punkte: 24%, 700\n3 Punkte: 36%, 1.050\n4 Punkte: 48%, 1.400\n5 Punkte: 60%, 1.750"
    local deCaps = dotNs.DeathMark.Parse(deTooltip)
    assert(deCaps and deCaps[5] == 1750, "DeathMark.Parse failed on localized dot thousands + color codes")

    -- Cast 5-CP Death Mark at now = 105, with Garrote ticking for 100 every 3s (2 ticks inside [105, 111], doubled = 400 -> 60% = 240)
    now = 105
    local garrote = {
        name = "Garrote", school = 1, targetKey = "mob-1",
        appliedAt = 104, nextTickAt = 107, expiresAt = 122, interval = 3,
        ticksSeen = 1, tickAvg = 100,
    }
    dotsByTarget["mob-1"] = { Garrote = garrote }
    local handled, key = dotNs.DeathMark.OnCast("mob-1", 1325758, "Death Mark", tooltip, 5, "read")
    assert(handled and key == "mob-1", "DeathMark.OnCast failed")
    assert(dotNs.DeathMark.HasActive(now) == true, "DeathMark must keep idle sleep awake")

    local entry = dotNs.DeathMark.Entry("mob-1", now)
    assert(entry and math.abs(entry.damage - 240) < 1e-6, "DeathMark dots-mode burst expected 240, got " .. tostring(entry and entry.damage))
    assert(entry.segmentOrder and entry.segmentOrder.rank == 1, "DeathMark entry must include segmentOrder for UTP sort")

    -- Cap mode returns full cap (1750)
    dotNs.db.deathMark = "cap"
    local capEntry = dotNs.DeathMark.Entry("mob-1", now)
    assert(capEntry and capEntry.damage == 1750, "DeathMark cap-mode expected 1750")

    -- Off mode returns nil
    dotNs.db.deathMark = "off"
    assert(dotNs.DeathMark.Entry("mob-1", now) == nil, "DeathMark off-mode must return nil")

    -- Past burstGrace drops the mark
    dotNs.db.deathMark = "dots"
    assert(dotNs.DeathMark.Entry("mob-1", now + 6.05) ~= nil, "DeathMark must stay during 0.1s burstGrace")
    assert(dotNs.DeathMark.Entry("mob-1", now + 6.2) == nil, "DeathMark must expire after burstGrace")
end

print("check_doesitdie_v1_port: ok")
